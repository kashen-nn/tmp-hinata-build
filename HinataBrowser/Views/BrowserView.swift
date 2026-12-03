import SwiftUI
import WebKit

/// 浏览器窗口：多标签页 + 顶部出口信息 + 检测工具菜单
/// 对标 AdsPower 的 profile 窗口。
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
                BrowserContentView(session: session, profile: profile,
                                   geoLine: geoLine, onClose: onClose)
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
                Text("代理可能不通，或定位服务没响应。可以重试，或用环境里手动设的语言/时区直接打开。")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button("重试定位") { Task { await resolveAndOpen() } }
                        .buttonStyle(AdsPrimaryButtonStyle())
                    Button("用手动设置直接打开") { openSession(with: profile, geo: nil) }
                        .buttonStyle(AdsSecondaryButtonStyle())
                }
                .frame(maxWidth: 320)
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
                // 写回也只带出口展示信息：语言/时区保持环境手动值，不覆盖
                var effective = profile
                if let m = profile.languagesManual?.first, !m.isEmpty {
                    effective.language = m
                }
                if profile.tzAuto, !fresh.timezoneID.isEmpty {
                    effective.timezoneID = fresh.timezoneID
                }
                if profile.langAuto, !fresh.language.isEmpty {
                    effective.language = fresh.language
                    effective.locale = fresh.language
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
        // 语言/时区以环境里手动设的为准（Mitchell 2026-12-02 定）：
        // 原「备用语言/备用时区」升为主要来源，自己手动切换；
        // 出口定位只供列表展示与 WebRTC 出口信息，绝不覆盖语言/时区，
        // 更不允许把本机真实时区/语言带进会话。
        if let m = profile.languagesManual?.first, !m.isEmpty {
            effective.language = m
        } else if effective.language.isEmpty, !geo.language.isEmpty {
            effective.language = geo.language
        }
        // 跟随出口模式（AdsPower 的 detected 来源）：开关打开时检测值优先
        if profile.tzAuto, !geo.timezoneID.isEmpty {
            effective.timezoneID = geo.timezoneID
        }
        if profile.langAuto, !geo.language.isEmpty {
            effective.language = geo.language
            effective.locale = geo.language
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
            effective.canvasNoiseID = Int.random(in: 1...1_999_999_999)
            effective.audioNoiseID = Int.random(in: 1...1_999_999_999)
            effective.rectsNoiseID = Int.random(in: 1...1_999_999_999)
            effective.webglNoiseID = Int.random(in: 1...1_999_999_999)
            let s = Int.random(in: 1...1_999_999_999)
            effective.sessionSeed = s
            // UA 只在还是预设原版时才换变体，用户手改过的 UA 不碰
            if effective.canvasNoiseID == 0 { effective.canvasNoiseID = stableNoiseSeed(for: effective.id, tag: "canvas") }
            if effective.audioNoiseID == 0 { effective.audioNoiseID = stableNoiseSeed(for: effective.id, tag: "audio") }
            if effective.rectsNoiseID == 0 { effective.rectsNoiseID = stableNoiseSeed(for: effective.id, tag: "rects") }
            if effective.webglNoiseID == 0 { effective.webglNoiseID = stableNoiseSeed(for: effective.id, tag: "webgl") }
            if DevicePreset.stockPreset(forUserAgent: effective.userAgent) != nil {
                effective.userAgent = DevicePreset.named(effective.presetID)
                    .variantUserAgent(seed: s)
            }
        }
        // 请求头语言与 AdsPower 对齐：AdsPower 从不写 AppleLanguages，BrowserScan
        // 顶部那行 language 恒等于手机系统语言、切环境不变。Hinata 早期
        // 按环境写这一项，真机三版实证只会串成上一个环境的语言
        // （v11 加拿大显 ja、v12 东京显 en-CA、v15 加州显 ja），故删除
        // 写入并清掉已存的污染值，回到与 AdsPower 相同的系统回退状态。
        // 页面内语言仍由注入层按环境跟随，不受此项影响。
        UserDefaults.standard.removeObject(forKey: "AppleLanguages")

        if let geo {
            let city = geo.city.isEmpty ? "" : " · \(geo.city)"
            geoLine = "\(geo.ip.isEmpty ? "?" : geo.ip) · \(geo.countryCode)\(city) · \(geo.timezoneID)"
        } else {
            geoLine = "手动设置 · \(effective.timezoneID) · \(effective.language)"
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

    // （content 已拆出为下方 BrowserContentView / TabAreaView：
    // BrowserView 本体只用 @State 持有会话、不订阅其变化，界面更新
    // 全靠偶然的其他状态变化捎带刷新——标签切换、总览开关、新建标签
    // 全都慢半拍甚至不动。拆出的两层用 @ObservedObject 正经订阅。）
}

// MARK: - 浏览器主界面（订阅会话状态）

struct BrowserContentView: View {
    @ObservedObject var session: BrowserSession
    let profile: BrowserProfile
    let geoLine: String
    var onClose: () -> Void

    @State private var showEnvActions = false
    /// 边缘球的垂直位置（占可用高度的比例，AdsPower BrowserEdgeBall 的锚点）
    @State private var ballFraction: CGFloat = 0.62

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 环境操作表（AdsPower BrowserEnvironmentActionsSheet 对应物）：
                // 挂在独立锚点上，不和标签切换器共用一个视图的弹出层。
                Color.clear.frame(width: 0, height: 0)
                    .sheet(isPresented: $showEnvActions) {
                        EnvironmentActionsSheet(
                            session: session,
                            profile: profile,
                            geoLine: geoLine,
                            onCloseEnv: onClose)
                    }

                if let tab = session.selectedTab {
                    TabAreaView(session: session, tab: tab, profile: profile,
                                ballFraction: $ballFraction,
                                showEnvActions: $showEnvActions,
                                containerSize: geo.size)
                        .id(tab.id)
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { session.showTabSwitcher },
            set: { session.showTabSwitcher = $0 })) {
            TabSwitcherView(session: session)
        }
    }
}

// MARK: - 当前标签显示层（订阅标签自身状态）

struct TabAreaView: View {
    @ObservedObject var session: BrowserSession
    @ObservedObject var tab: TabSession
    let profile: BrowserProfile
    @Binding var ballFraction: CGFloat
    @Binding var showEnvActions: Bool
    let containerSize: CGSize
    @FocusState private var addressFocused: Bool

    var body: some View {
        ZStack {
            // 网页铺满整屏，工具栏贴底（AdsPower 式实面底栏，不再悬浮玻璃）
            WebViewContainer(webView: tab.webView)
                .ignoresSafeArea()

            // 起始页：标签还没有任何网址时显示（AdsPower BrowserStartPage
            // 对应物：快捷入口宫格 + BrowserScan 检测卡）
            if tab.webView.url == nil {
                StartPageView(profile: profile) { url in
                    session.load(url, in: tab)
                }
                .ignoresSafeArea(edges: .top)
            }

            // 首屏就失败（还没有任何已提交页面）：整页失败视图
            // （AdsPower BrowserNavigationFailureView 对应物），
            // 盖住起始页；已有内容后的失败仍走顶部横幅。
            if tab.webView.url == nil, let err = tab.errorText {
                NavigationFailureView(message: err, target: tab.urlText) {
                    tab.errorText = nil
                    session.load(tab.urlText, in: tab)
                }
                .ignoresSafeArea(edges: .top)
            }

            VStack(spacing: 0) {
                if let err = tab.errorText, tab.webView.url != nil {
                    errorBanner(err)
                        .padding(.horizontal, 14)
                        .padding(.top, 6)
                }
                Spacer()
                if tab.chromeCollapsed {
                    // 收起态由边缘球接管（见下方 overlay），这里不占位
                    EmptyView()
                } else {
                    if tab.isLoading && tab.estimatedProgress < 1 {
                        ProgressView(value: tab.estimatedProgress)
                            .progressViewStyle(.linear)
                            .tint(AdsTheme.brand)
                    }
                    adsToolbar()
                }
            }

            // AdsPower 边缘球：工具栏收起后贴在右边缘的小圆球，
            // 可上下拖动，点它展开工具栏。
            if tab.chromeCollapsed {
                edgeBall(height: containerSize.height, width: containerSize.width)
            }
        }
    }

    // MARK: - 边缘球

    private func edgeBall(height: CGFloat, width: CGFloat) -> some View {
        let diameter: CGFloat = 46
        let y = min(max(ballFraction * height, 90), max(height - 120, 90))
        return ZStack {
            Circle().fill(AdsTheme.surface)
            AdsPowerMark(size: 25)
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: Color.black.opacity(0.22), radius: 10, y: 3)
        .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        .position(x: width - diameter / 2 - 6, y: y)
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { v in
                    ballFraction = min(max(v.location.y / max(height, 1), 0.12), 0.92)
                }
        )
        .onTapGesture { tab.expandChrome() }
    }

    // MARK: - 底部工具栏（AdsPower BrowserBottomToolbar 对应物）

    /// 贴底实面工具栏：‹ › 地址栏 刷新 标签 详情，全在同一条里；
    /// 地址编辑中切换成「地址栏 + 取消」（AdsPower 的 onEdit/onCancel 形态）。
    private func adsToolbar() -> some View {
        HStack(spacing: 2) {
            if !addressFocused {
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
            }

            // 地址区：浅灰圆角输入框（AdsPower 的地址栏样式），左对齐
            HStack(spacing: 6) {
                Image(systemName: tab.webView.url?.scheme == "https" ? "lock.fill" : "magnifyingglass")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("搜索或输入网站", text: Binding(
                    get: { tab.urlText },
                    set: { tab.urlText = $0 }
                ))
                .textFieldStyle(.plain)
                .autocapitalization(.none)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.go)
                .focused($addressFocused)
                .onSubmit { session.load(tab.urlText, in: tab) }

                if tab.isLoading {
                    Button { tab.webView.stopLoading() } label: {
                        Image(systemName: "xmark").font(.caption.weight(.bold))
                    }
                } else if tab.webView.url != nil && !addressFocused {
                    Button { session.load(tab.urlText, in: tab) } label: {
                        Image(systemName: "arrow.clockwise").font(.caption.weight(.bold))
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .frame(maxWidth: .infinity)

            if addressFocused {
                Button("取消") {
                    tab.urlText = tab.webView.url?.absoluteString ?? tab.urlText
                    addressFocused = false
                }
                .font(.body)
                .foregroundStyle(AdsTheme.brand)
                .padding(.horizontal, 6)
            } else {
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
                            .background(AdsTheme.brand, in: Capsule())
                            .offset(x: 1, y: 3)
                    }
                }

                // 详情按钮：打开环境操作表（AdsPower 的 onDetails）
                Button {
                    showEnvActions = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .frame(width: 38, height: 44)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .background(
            AdsTheme.surface
                .shadow(color: Color.black.opacity(0.10), radius: 10, y: -2)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func errorBanner(_ text: String) -> some View {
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
            .foregroundStyle(AdsTheme.brand)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 环境操作表（AdsPower BrowserEnvironmentActionsSheet 对应物）

struct EnvironmentActionsSheet: View {
    @ObservedObject var session: BrowserSession
    let profile: BrowserProfile
    let geoLine: String
    var onCloseEnv: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetHandle()
            HStack(spacing: 12) {
                ProfileAvatar(profile: profile, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name).font(.headline)
                    Text(geoLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            List {
                Section("指纹检测") {
                    ForEach(BrowserSession.detectorURLs, id: \.1) { item in
                        Button(item.0) {
                            dismiss()
                            session.load(item.1)
                        }
                        .foregroundStyle(.primary)
                    }
                }
                Section {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            session.showTabSwitcher = true
                        }
                    } label: {
                        Label("管理标签页（\(session.tabs.count)）", systemImage: "square.on.square")
                    }
                    Button {
                        dismiss()
                        session.newTab()
                    } label: {
                        Label("新建标签页", systemImage: "plus.square")
                    }
                    // 手动隐藏/显示导航栏：此前只能靠滑动自动收起 +
                    // 点边缘球展开，没有显式开关（Mitchell 2026-12-03 要求加）。
                    Button {
                        dismiss()
                        session.selectedTab?.chromeCollapsed.toggle()
                    } label: {
                        Label(session.selectedTab?.chromeCollapsed == true
                                ? "显示导航栏" : "隐藏导航栏",
                              systemImage: session.selectedTab?.chromeCollapsed == true
                                ? "eye" : "eye.slash")
                    }
                }
                Section {
                    Button(role: .destructive) {
                        dismiss()
                        Task { await session.clearData() }
                    } label: {
                        Label("清除本环境全部数据", systemImage: "trash")
                    }
                    Button(role: .destructive) {
                        dismiss()
                        onCloseEnv()
                    } label: {
                        Label("关闭环境", systemImage: "xmark.circle")
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }
}

// MARK: - 起始页（AdsPower BrowserStartPage 对应物）

struct StartPageView: View {
    let profile: BrowserProfile
    var onOpen: (String) -> Void

    private let shortcuts: [(String, String, String)] = [
        // (名称, 网址, SF Symbol)
        ("BrowserScan", "https://www.browserscan.net", "shield.checkered"),
        ("IP 查询", "https://ip.sb", "network"),
        ("Google", "https://www.google.com", "magnifyingglass"),
        ("YouTube", "https://www.youtube.com", "play.rectangle.fill"),
        ("TikTok", "https://www.tiktok.com", "music.note"),
        ("Instagram", "https://www.instagram.com", "camera.fill"),
        ("X", "https://x.com", "at"),
        ("GitHub", "https://github.com", "chevron.left.forwardslash.chevron.right")
    ]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    var body: some View {
        ZStack {
            Color(red: 0.94, green: 0.96, blue: 1.0)
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        AdsPowerMark(size: 54)
                        Text(profile.name)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(AdsTheme.navy)
                        Text("在下方地址栏搜索或输入网址")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.top, 64)

                    // BrowserScan 检测卡（AdsPower 起始页的官方检测入口对应物）
                    Button { onOpen("https://www.browserscan.net") } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "shield.checkered")
                                .font(.title3).foregroundStyle(AdsTheme.brand)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("BrowserScan 指纹检测").font(.subheadline.weight(.semibold))
                                Text("检查这个环境的指纹一致性")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: Color.black.opacity(0.05), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)

                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(shortcuts, id: \.1) { item in
                            Button { onOpen(item.1) } label: {
                                VStack(spacing: 7) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(Color.white)
                                            .shadow(color: Color.black.opacity(0.05), radius: 5, y: 2)
                                        Image(systemName: item.2)
                                            .font(.title3)
                                            .foregroundStyle(AdsTheme.navy)
                                    }
                                    .frame(height: 54)
                                    Text(item.0)
                                        .font(.caption2)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }
}

// MARK: - 标签页切换器

/// 导航失败整页（AdsPower BrowserNavigationFailureView 对应物）。
struct NavigationFailureView: View {
    var message: String
    var target: String
    var onRetry: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            AdsTheme.ambientBackground(colorScheme)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                AdsPowerMark(size: 54)
                    .opacity(0.4)
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 40))
                    .foregroundStyle(.orange)
                Text("页面加载失败")
                    .font(.headline)
                    .foregroundStyle(AdsTheme.navy)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if !target.isEmpty {
                    Text(target)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                Button("重新加载", action: onRetry)
                    .buttonStyle(AdsPrimaryButtonStyle())
                    .padding(.top, 6)
            }
            .padding(32)
        }
    }
}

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
            // AdsPower 式实面底（标签表带缩略图 + 搜索）
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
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
                        // 新标签先落在原生起始页（秒开），不立刻去加载
                        // 起始网址——每次新建都走一遍网络，慢的就是这儿。
                        session.newTab()
                        session.showTabSwitcher = false
                        dismiss()
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                    }
                    .background(AdsTheme.card, in: Circle())
                    .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: Color.black.opacity(0.10), radius: 8, y: 2)
                    Spacer()
                    Button("完成") {
                        // 关不掉的修法：不单靠 dismiss()——呈现状态的
                        // 真源是 session.showTabSwitcher，必须显式置假，
                        // 与 + 按钮一直以来的写法对齐。
                        session.showTabSwitcher = false
                        dismiss()
                    }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(AdsTheme.brand)
                        .padding(.horizontal, 18)
                        .frame(height: 44)
                        .background(AdsTheme.card, in: Capsule())
                        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                        .shadow(color: Color.black.opacity(0.10), radius: 8, y: 2)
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
                    Circle().fill(AdsTheme.brand).frame(width: 6, height: 6)
                }
                Text(tab.title)
                    .font(.caption.weight(isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 9).padding(.vertical, 7)
        }
        .background(AdsTheme.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .stroke(isCurrent ? AdsTheme.brand : Color.primary.opacity(0.10),
                    lineWidth: isCurrent ? 1.5 : 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            session.select(tab)
            session.persistTabs()
            session.showTabSwitcher = false
            dismiss()
        }
    }
}
