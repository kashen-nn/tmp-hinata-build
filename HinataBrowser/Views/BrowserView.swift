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

    var body: some View {
        Group {
            if let session {
                content(session)
            } else {
                loadingView
            }
        }
        .task {
            if session == nil && resolving { await resolveAndOpen() }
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
        let geo = await GeoService.resolve(for: profile)
        guard let geo else {
            resolving = false
            geoFailed = true
            return
        }
        var effective = profile
        if !geo.timezoneID.isEmpty { effective.timezoneID = geo.timezoneID }
        if !geo.language.isEmpty { effective.language = geo.language }
        openSession(with: effective, geo: geo)
        onResolved(effective, geo)
    }

    private func openSession(with effective: BrowserProfile, geo: GeoResult?) {
        // 系统级语言对齐（best-effort）：WebKit 的默认倾向与之一致
        let short = String(effective.language.prefix(2))
        UserDefaults.standard.set([effective.language, short, "en-US"], forKey: "AppleLanguages")
        UserDefaults.standard.set(effective.language, forKey: "AppleLocale")

        if let geo {
            let city = geo.city.isEmpty ? "" : " · \(geo.city)"
            geoLine = "\(geo.ip.isEmpty ? "?" : geo.ip) · \(geo.countryCode)\(city) · \(geo.timezoneID)"
        } else {
            geoLine = "备用设置 · \(effective.timezoneID) · \(effective.language)"
        }
        let s = BrowserSession(profile: effective, geo: geo)
        session = s
        // target=_blank 与新窗口请求
        NotificationCenter.default.addObserver(
            forName: .hinataOpenNewTab, object: nil, queue: .main
        ) { note in
            guard let url = note.userInfo?["url"] as? String, !url.isEmpty else { return }
            Task { @MainActor in s.loadInNewTab(url) }
        }
    }

    // MARK: - 主界面

    private func content(_ session: BrowserSession) -> some View {
        VStack(spacing: 0) {
            header(session)
            if let tab = session.selectedTab {
                addressBar(session, tab)
                if let err = tab.errorText {
                    errorBanner(err, session: session, tab: tab)
                }
                ZStack(alignment: .top) {
                    WebViewContainer(webView: tab.webView)
                        .id(tab.id)
                    if tab.isLoading && tab.estimatedProgress < 1 {
                        ProgressView(value: tab.estimatedProgress)
                            .progressViewStyle(.linear)
                            .tint(.accentColor)
                    }
                }
                bottomBar(session, tab)
            }
        }
        .sheet(isPresented: Binding(
            get: { session.showTabSwitcher },
            set: { session.showTabSwitcher = $0 })) {
            TabSwitcherView(session: session)
        }
    }

    // MARK: 头部

    private func header(_ session: BrowserSession) -> some View {
        HStack(spacing: 8) {
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill").font(.title3)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(profile.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(geoLine).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Menu {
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
                        session.loadInNewTab("about:blank")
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
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: 地址栏

    private func addressBar(_ session: BrowserSession, _ tab: TabSession) -> some View {
        HStack(spacing: 8) {
            TextField("网址或搜索", text: Binding(
                get: { tab.urlText },
                set: { tab.urlText = $0 }
            ))
            .textFieldStyle(.plain)
            .autocapitalization(.none)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .submitLabel(.go)
            .onSubmit { session.load(tab.urlText, in: tab) }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))

            if tab.isLoading {
                Button { tab.webView.stopLoading() } label: {
                    Image(systemName: "xmark")
                }
            } else {
                Button { session.load(tab.urlText, in: tab) } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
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
        .background(Color.orange.opacity(0.12))
    }

    // MARK: 底部

    private func bottomBar(_ session: BrowserSession, _ tab: TabSession) -> some View {
        HStack(spacing: 24) {
            Button { tab.webView.goBack() } label: {
                Image(systemName: "chevron.backward")
            }.disabled(!tab.canGoBack)

            Button { tab.webView.goForward() } label: {
                Image(systemName: "chevron.forward")
            }.disabled(!tab.canGoForward)

            Button {
                if tab.webView.canGoBack { tab.webView.goBack() }
            } label: {
                Image(systemName: "arrow.uturn.backward").opacity(tab.canGoBack ? 1 : 0.3)
            }

            Spacer()

            Button {
                session.showTabSwitcher = true
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "square.on.square")
                    Text("\(session.tabs.count)").font(.caption2)
                }
            }

            Button { session.loadInNewTab("about:blank") } label: {
                Image(systemName: "plus.square")
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .background(.bar)
    }
}

// MARK: - 标签页切换器

struct TabSwitcherView: View {
    @ObservedObject var session: BrowserSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(session.tabs) { tab in
                    Button {
                        session.selectedTabID = tab.id
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: tab.id == session.selectedTab?.id
                                  ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(tab.id == session.selectedTab?.id
                                                 ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tab.title).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                                if let host = tab.webView.url?.host {
                                    Text(host).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer()
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            session.closeTab(tab)
                        } label: {
                            Label("关闭", systemImage: "xmark")
                        }
                    }
                }
            }
            .navigationTitle("标签页")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭全部") {
                        session.closeAll()
                        dismiss()
                    }.foregroundStyle(.red)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        session.newTab(url: "about:blank")
                        dismiss()
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
