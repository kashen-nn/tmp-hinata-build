import SwiftUI
import WebKit

/// 浏览器窗口：多标签页 + 顶部出口信息 + 检测工具菜单
/// 对标 Octo 的 profile 窗口。
struct BrowserView: View {
    let profile: BrowserProfile
    var onClose: () -> Void
    var onResolved: (BrowserProfile, GeoResult?) -> Void = { _, _ in }

    @State private var session: BrowserSession? = nil
    @State private var geoLine = ""
    @State private var resolving = true
    @State private var geoFailed = false
    @State private var newTabObserver: NSObjectProtocol? = nil

    var body: some View {
        Group {
            if let session {
                content(session)
            } else {
                loadingView
            }
        }
        .task {
            if session == nil && resolving {
                await resolveAndOpen()
                // 定位流程被打断且没开成会话：落到失败界面给重试入口，
                // 不再无限转圈（此前 resolving 永不置 false，重试分支是死代码）。
                if session == nil { resolving = false; geoFailed = true }
            }
        }
        .onDisappear {
            session?.persistTabs()
            // 注销新标签通知观察者并清掉本会话在导航代理里的登记：
            // 此前从不注销，关掉的环境会一直占内存，还会在后台响应
            // 其他环境的 target=_blank 链接、偷偷加载页面。
            if let newTabObserver {
                NotificationCenter.default.removeObserver(newTabObserver)
            }
            if let session {
                TabNavigationProxy.shared.unregisterAll(session.tabs)
            }
        }
    }

    // MARK: - 定位中

    private var loadingView: some View {
        VStack(spacing: 16) {
            HStack {
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill").font(.title3)
                }
                Spacer()
            }
            .padding(.horizontal)
            Spacer()
            if resolving {
                ProgressView().controlSize(.large)
                Text("正在按出口 IP 定位语言/时区…").font(.headline)
                Text("查询走本环境自己的代理，拿到出口的国家、时区与语言后再打开网页。")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle).foregroundStyle(.orange)
                Text("定位失败").font(.headline)
                Text("代理可能不通，或定位服务没响应。可以重试，或用环境里保存的备用语言/时区直接打开。")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button("重试定位") { Task { await resolveAndOpen() } }
                        .buttonStyle(.borderedProminent)
                    Button("用备用设置直接打开") { openSession(with: profile, geo: nil) }
                }
            }
            Spacer()
            Text("环境：\(profile.name) · \(profile.proxySummary)")
                .font(.caption2).foregroundStyle(.tertiary)
                .padding(.bottom)
        }
        .padding()
    }

    // MARK: - 定位与开窗

    private func resolveAndOpen() async {
        resolving = true
        // 有上次的定位缓存：立刻开窗（重进环境秒开），新定位在后台刷新缓存
        if let cached = GeoService.cachedGeo(for: profile) {
            openWithGeo(cached)
            if let fresh = await GeoService.resolve(for: profile) {
                // 只刷新缓存和已存环境（onResolved 里写回），下次打开就是新出口的设置。
                // 不再当场重建会话——那会把正在加载的页面全部推倒重来，开窗卡半天。
                GeoService.saveGeo(fresh, for: profile)
                var effective = profile
                if !fresh.timezoneID.isEmpty { effective.timezoneID = fresh.timezoneID }
                if let m = profile.languagesManual?.first, !m.isEmpty {
                    effective.language = m
                } else if !fresh.language.isEmpty {
                    effective.language = fresh.language
                }
                onResolved(effective, fresh)
            }
            return
        }
        // 没缓存：最多等 6 秒。定位只是为了对齐语言/时区，
        // 绝不能因为它慢或失败就把用户堵在加载页进不去。
        let geo = await resolveWithCap(seconds: 6)
        if let geo {
            GeoService.saveGeo(geo, for: profile)
            openWithGeo(geo)
        } else {
            openSession(with: profile, geo: nil)
            onResolved(profile, nil)
        }
    }

    private func openWithGeo(_ geo: GeoResult) {
        var effective = profile
        if !geo.timezoneID.isEmpty { effective.timezoneID = geo.timezoneID }
        // 语言来源（Octo 枚举）：manual 手动列表优先，其次 ip 出口定位
        if let m = profile.languagesManual?.first, !m.isEmpty {
            effective.language = m
        } else if !geo.language.isEmpty {
            effective.language = geo.language
        }
        openSession(with: effective, geo: geo)
        onResolved(effective, geo)
    }

    /// 定位与 6 秒上限赛跑：先到先用，超时返回 nil（调用方用环境自带设置开窗）。
    private func resolveWithCap(seconds: Double) async -> GeoResult? {
        await withTaskGroup(of: GeoResult?.self) { group in
            group.addTask { await GeoService.resolve(for: profile) }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func openSession(with effectiveIn: BrowserProfile, geo: GeoResult?) {
        // 每次打开自动换指纹（编辑页可关）：给本次会话掷一个新种子，
        // UA 版本变体、WebRTC 本地 IP、Canvas/音频噪声都由种子派生，
        // 整套一起换；存档里的指纹不改，关掉开关即回到固定模式
        var effective = effectiveIn
        if effective.autoRotateFingerprint {
            let s = Int.random(in: 1...1_999_999_999)
            effective.sessionSeed = s
            // UA 只在还是预设原版时才换变体，用户手改过的 UA 不碰
            if DevicePreset.stockPreset(forUserAgent: effective.userAgent) != nil {
                effective.userAgent = DevicePreset.named(effective.presetID)
                    .variantUserAgent(seed: s)
            }
        }
        // 请求头语言对齐：BrowserScan 顶部那行 language 读的是请求头
        // Accept-Language（v9 真机 A/B 实证：不写时它就是系统 zh-CN，
        // 与 JS 层无关）。Octo 是原生 App 不写这一项，但在 LC 里宿主
        // 进程的默认语言就是系统语言，不写则永远对不齐——这是 LC
        // 环境强制的等效处理（同 remove(forIdentifier:) 的绕行性质）。
        // 值来自 Octo 式定位（effective.language = ipapi languages 首项）。
        let short = String(effective.language.prefix(2))
        UserDefaults.standard.set([effective.language, short, "en-US"], forKey: "AppleLanguages")

        if let geo {
            let city = geo.city.isEmpty ? "" : " · \(geo.city)"
            geoLine = "\(geo.ip.isEmpty ? "?" : geo.ip) · \(geo.countryCode)\(city) · \(geo.timezoneID)"
        } else {
            geoLine = "备用设置 · \(effective.timezoneID) · \(effective.language)"
        }
        let s = BrowserSession(profile: effective, geo: geo)
        session = s
        // target=_blank 与新窗口请求（令牌存下来，关窗时在 onDisappear 注销）
        newTabObserver = NotificationCenter.default.addObserver(
            forName: .hinataOpenNewTab, object: nil, queue: .main
        ) { note in
            guard let url = note.userInfo?["url"] as? String, !url.isEmpty else { return }
            Task { @MainActor in s.loadInNewTab(url) }
        }
    }

    // MARK: - 主界面

    private func content(_ session: BrowserSession) -> some View {
        ZStack {
            // 网页铺满整屏，工具栏悬浮在上面（新版 Safari 的样子）
            if let tab = session.selectedTab {
                WebViewContainer(webView: tab.webView)
                    .id(tab.id)
                    .ignoresSafeArea()
            }

            VStack(spacing: 8) {
                // Safari 式：顶部没有任何栏，出口信息收进底部栏的菜单里
                if let tab = session.selectedTab, let err = tab.errorText {
                    errorBanner(err, session: session, tab: tab)
                }
                Spacer()
                if let tab = session.selectedTab {
                    if tab.isLoading && tab.estimatedProgress < 1 {
                        ProgressView(value: tab.estimatedProgress)
                            .progressViewStyle(.linear)
                            .tint(.accentColor)
                            .padding(.horizontal, 6)
                    }
                    floatingBottomBar(session, tab)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        .sheet(isPresented: Binding(
            get: { session.showTabSwitcher },
            set: { session.showTabSwitcher = $0 })) {
            TabSwitcherView(session: session)
        }
    }

    // MARK: 菜单（Safari 式：收进底部栏右端的 ··· 里）

    @ViewBuilder
    private func safariMenuContent(_ session: BrowserSession) -> some View {
        Section(profile.name) {
            Text(geoLine)
        }
        Section("指纹检测") {
            ForEach(BrowserSession.detectorURLs, id: \.1) { item in
                Button(item.0) { session.load(item.1) }
            }
        }
        Section {
            Button {
                session.showTabSwitcher = true
            } label: {
                Label("管理标签页（\(session.tabs.count)）", systemImage: "square.on.square")
            }
            Button {
                session.newTab(url: session.profile.startURL)
            } label: {
                Label("新建标签页", systemImage: "plus.square")
            }
        }
        Section {
            Button(role: .destructive) {
                Task { await session.clearData() }
            } label: {
                Label("清除本环境全部数据", systemImage: "trash")
            }
            Button(role: .destructive, action: onClose) {
                Label("关闭环境", systemImage: "xmark.circle")
            }
        }
    }

    private func errorBanner(_ text: String, session: BrowserSession, tab: TabSession) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(text).font(.caption).lineLimit(2)
            Spacer()
            Button("重试") {
                tab.errorText = nil
                session.load(tab.urlText, in: tab)
            }
            .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 底部

    private func floatingBottomBar(_ session: BrowserSession, _ tab: TabSession) -> some View {
        Group {
            if tab.chromeCollapsed {
                collapsedBottomBar(session, tab)
            } else {
                expandedBottomBar(session, tab)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: tab.chromeCollapsed)
    }

    /// 收起态（Safari 式）：只剩一条小胶囊，显示当前域名；点它展开，
    /// 右边小圆按钮照样能打开标签页总览。
    private func collapsedBottomBar(_ session: BrowserSession, _ tab: TabSession) -> some View {
        HStack(spacing: 10) {
            Spacer()
            Button { tab.expandChrome() } label: {
                Text(tab.webView.url?.host ?? tab.urlText)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .frame(height: 34)
            }
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
            Button { session.showTabSwitcher = true } label: {
                Image(systemName: "square.on.square")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 34, height: 34)
            }
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
            Spacer()
        }
    }

    /// Safari 式展开态：整条底栏是 ONE 颗悬浮玻璃胶囊，
    /// ‹ › 地址 分享 标签 ··· 全在同一条里，不再拆成几个圆按钮。
    private func expandedBottomBar(_ session: BrowserSession, _ tab: TabSession) -> some View {
        HStack(spacing: 2) {
            Button { tab.webView.goBack() } label: {
                Image(systemName: "chevron.backward")
                    .font(.body.weight(.semibold))
                    .frame(width: 38, height: 44)
            }
            .disabled(!tab.canGoBack)
            .opacity(tab.canGoBack ? 1 : 0.35)

            Button { tab.webView.goForward() } label: {
                Image(systemName: "chevron.forward")
                    .font(.body.weight(.semibold))
                    .frame(width: 38, height: 44)
            }
            .disabled(!tab.canGoForward)
            .opacity(tab.canGoForward ? 1 : 0.35)

            // 地址区：胶囊内嵌的输入区，居中显示（Safari 的样子）
            HStack(spacing: 6) {
                Image(systemName: tab.webView.url?.scheme == "https" ? "lock.fill" : "magnifyingglass")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("搜索或输入网站", text: Binding(
                    get: { tab.urlText },
                    set: { tab.urlText = $0 }
                ))
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .autocapitalization(.none)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.go)
                .onSubmit { session.load(tab.urlText, in: tab) }

                if tab.isLoading {
                    Button { tab.webView.stopLoading() } label: {
                        Image(systemName: "xmark").font(.caption.weight(.bold))
                    }
                } else if tab.webView.url != nil {
                    Button { session.load(tab.urlText, in: tab) } label: {
                        Image(systemName: "arrow.clockwise").font(.caption.weight(.bold))
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(Color.primary.opacity(0.06), in: Capsule())
            .frame(maxWidth: .infinity)

            // 分享（Safari 底栏的固定位置之一）
            if let url = tab.webView.url {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.weight(.semibold))
                        .frame(width: 38, height: 44)
                }
            }

            // 标签页总览 + 数量
            Button {
                session.showTabSwitcher = true
            } label: {
                Image(systemName: "square.on.square")
                    .font(.body.weight(.semibold))
                    .frame(width: 38, height: 44)
            }
            .overlay(alignment: .topTrailing) {
                if session.tabs.count > 1 {
                    Text("\(session.tabs.count)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Color.accentColor, in: Capsule())
                        .offset(x: 1, y: 3)
                }
            }

            // ··· 菜单：环境信息、检测、数据、关闭环境都在这
            Menu {
                safariMenuContent(session)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: 38, height: 44)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        .shadow(color: Color.black.opacity(0.14), radius: 12, y: 4)
    }
}

// MARK: - 标签页切换器

struct TabSwitcherView: View {
    @ObservedObject var session: BrowserSession
    @Environment(\.dismiss) private var dismiss
    @State private var tabSearch = ""

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private var visibleTabs: [TabSession] {
        let q = tabSearch.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return session.tabs }
        return session.tabs.filter {
            $0.title.lowercased().contains(q)
                || ($0.webView.url?.host ?? "").lowercased().contains(q)
                || $0.urlText.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(visibleTabs) { tab in
                        tabCard(tab)
                    }
                }
                .padding(14)
            }
            // Safari 标签总览是素面模糊底，不要彩色渐变
            .background(Rectangle().fill(.ultraThinMaterial).ignoresSafeArea())
            .searchable(text: $tabSearch, prompt: "搜索标签页")
            .navigationTitle("\(session.tabs.count) 个标签页")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button(role: .destructive) {
                            session.closeAll()
                            dismiss()
                        } label: {
                            Label("关闭全部标签页", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                // Safari 式底部浮条：左 + 新建，右 完成
                HStack {
                    Button {
                        session.newTab(url: session.profile.startURL)
                        session.showTabSwitcher = false
                        dismiss()
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                    }
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
                    Spacer()
                    Button("完成") { dismiss() }
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 18)
                        .frame(height: 44)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                        .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .onAppear { session.captureAllSnapshots() }
        }
        .presentationDetents([.large])
    }

    private func tabCard(_ tab: TabSession) -> some View {
        let isCurrent = tab.id == session.selectedTab?.id
        return VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let img = tab.snapshot {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Color.primary.opacity(0.05)
                            VStack(spacing: 6) {
                                Image(systemName: "globe")
                                    .font(.title2).foregroundStyle(.secondary)
                                Text(tab.webView.url?.host ?? "")
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .clipped()

                Button {
                    session.closeTab(tab)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.45))
                        .padding(6)
                }
            }

            HStack(spacing: 5) {
                if isCurrent {
                    Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                }
                Text(tab.title)
                    .font(.caption.weight(isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 9).padding(.vertical, 7)
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .stroke(isCurrent ? Color.accentColor : Color.primary.opacity(0.10),
                    lineWidth: isCurrent ? 1.5 : 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            session.select(tab)
            session.persistTabs()
            dismiss()
        }
    }
}
