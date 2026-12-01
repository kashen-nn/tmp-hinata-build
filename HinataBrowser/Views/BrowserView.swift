import SwiftUI
import WebKit

/// 浏览器窗口：多标签页 + 顶部出口信息 + 检测工具菜单
struct BrowserView: View {
    let profile: BrowserProfile
    var onClose: () -> Void
    var onResolved: (BrowserProfile, GeoResult?) -> Void = { _, _ in }

    @StateObject private var session: BrowserSession
    @State private var geoLine: String
    @State private var newTabObserver: NSObjectProtocol? = nil
    @State private var started = false

    init(profile: BrowserProfile,
         onClose: @escaping () -> Void,
         onResolved: @escaping (BrowserProfile, GeoResult?) -> Void = { _, _ in }) {
        self.profile = profile
        self.onClose = onClose
        self.onResolved = onResolved
        // 用已保存的出口信息作为默认展示，避免开窗瞬间空白
        let line: String
        if profile.lastExitIP.isEmpty {
            line = "备用设置 · \(profile.timezoneID) · \(profile.language)"
        } else {
            let city = profile.lastExitCity.isEmpty ? "" : " · \(profile.lastExitCity)"
            line = "\(profile.lastExitIP) · \(profile.lastExitCountry)\(city) · \(profile.timezoneID)"
        }
        _geoLine = State(initialValue: line)
        // 注意：这里只捕获入参 profile，不能捕获 self
        _session = StateObject(wrappedValue: BrowserSession(profile: profile, geo: nil))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let tab = session.selectedTab {
                addressBar(tab)
                if let err = tab.errorText {
                    errorBanner(err, tab: tab)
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
                bottomBar(tab)
            } else {
                Spacer()
            }
        }
        .task {
            // 定位只在首次出现时做一次，结果回写给列表
            guard !started else { return }
            started = true
            let geo = await GeoService.resolve(for: profile)
            if let geo {
                var effective = profile
                if !geo.timezoneID.isEmpty { effective.timezoneID = geo.timezoneID }
                if !geo.language.isEmpty { effective.language = geo.language }
                let city = geo.city.isEmpty ? "" : " · \(geo.city)"
                geoLine = "\(geo.ip.isEmpty ? "?" : geo.ip) · \(geo.countryCode)\(city) · \(geo.timezoneID)"
                onResolved(effective, geo)
            }
            session.start()
        }
        .onAppear {
            newTabObserver = NotificationCenter.default.addObserver(
                forName: .hinataOpenNewTab, object: nil, queue: .main
            ) { [weak session] note in
                guard let url = note.userInfo?["url"] as? String, !url.isEmpty,
                      let session else { return }
                Task { @MainActor in session.loadInNewTab(url) }
            }
        }
        .onDisappear {
            if let newTabObserver {
                NotificationCenter.default.removeObserver(newTabObserver)
            }
        }
        .sheet(isPresented: $session.showTabSwitcher) {
            // 用 ObservedObject 包装，避免把整个 BrowserSession 交给子视图重新持有
            TabSwitcherView(session: session)
        }
    }

    // MARK: 头部

    private var header: some View {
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

    private func addressBar(_ tab: TabSession) -> some View {
        HStack(spacing: 8) {
            TextField("网址或搜索", text: Binding(
                get: { tab.urlText },
                set: { tab.urlText = $0 }
            ))
            .textFieldStyle(.plain)
            .textInputAutocapitalization(.never)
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

    private func errorBanner(_ text: String, tab: TabSession) -> some View {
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

    private func bottomBar(_ tab: TabSession) -> some View {
        HStack(spacing: 24) {
            Button { tab.webView.goBack() } label: {
                Image(systemName: "chevron.backward")
            }.disabled(!tab.canGoBack)

            Button { tab.webView.goForward() } label: {
                Image(systemName: "chevron.forward")
            }.disabled(!tab.canGoForward)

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
