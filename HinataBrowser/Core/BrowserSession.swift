import SwiftUI
import WebKit
import Network
import Combine

// MARK: - 表单快照（原生侧存储）

/// Holds the latest form-submit snapshot, delivered by the injected
/// script through a WKScriptMessageHandler and stored ONLY on the native
/// side. (v1/v2 kept it in a page-visible JS global that included
/// password fields — any script on the page could read it.)
final class FormSnapshotStore {
    var latest: [String: Any]? = nil

    func consume() -> [String: Any]? {
        defer { latest = nil }
        return latest
    }
}

final class FormMessageHandler: NSObject, WKScriptMessageHandler {
    let store: FormSnapshotStore
    init(store: FormSnapshotStore) { self.store = store }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let json = message.body as? String,
              let data = json.data(using: .utf8),
              let form = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return }
        store.latest = form
    }
}

// MARK: - 单个标签页

/// 一个标签页是一个独立 WKWebView，但**共享**同一 WebViewConfiguration
/// 里的 WKWebsiteDataStore —— 所以同环境的多个标签页 Cookie/存储互通，
/// 跨环境完全隔离。这也正是桌面浏览器的行为。
@MainActor
final class TabSession: ObservableObject, Identifiable {
    let id = UUID()
    let webView: WKWebView
    @Published var urlText: String = ""
    @Published var title: String = "新标签页"
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = false
    @Published var estimatedProgress: Double = 0
    @Published var errorText: String? = nil
    /// 页面快照（标签页总览网格用，对标 Safari）
    @Published var snapshot: UIImage? = nil
    /// 恢复时先记下网址、切到这个标签才真正加载（懒加载，不然开窗时所有标签一起加载卡半天）
    var pendingURL: String? = nil
    /// 工具栏收起状态（Safari 式：下滑收起、上滑展开）
    @Published var chromeCollapsed: Bool = false
    private var lastScrollY: CGFloat = 0

    func expandChrome() { chromeCollapsed = false }

    private var observations: [NSKeyValueObservation] = []
    private var errorObservers: [NSObjectProtocol] = []

    init(configuration: WKWebViewConfiguration) {
        // 给一个真实尺寸：没被显示过的标签页也能截快照（总览网格用）
        let wv = WKWebView(frame: UIScreen.main.bounds, configuration: configuration)
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = true
        self.webView = wv
        observe()
    }

    private func observe() {
        observations.append(webView.scrollView.observe(\.contentOffset, options: [.new]) { [weak self] sv, _ in
            let y = sv.contentOffset.y
            Task { @MainActor in
                guard let self else { return }
                let dy = y - self.lastScrollY
                if y < 80 {
                    if self.chromeCollapsed { self.chromeCollapsed = false }
                } else if dy > 5 {
                    if !self.chromeCollapsed { self.chromeCollapsed = true }
                } else if dy < -5 {
                    if self.chromeCollapsed { self.chromeCollapsed = false }
                }
                self.lastScrollY = y
            }
        })

        observations.append(webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in
                self?.title = (wv.title?.isEmpty == false ? wv.title! : (wv.url?.host ?? "新标签页"))
            }
        })
        observations.append(webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in
                guard let url = wv.url else { return }
                // 只在加载完成后同步地址栏：加载中途的跳转会不断改 URL，
                // 恒真条件会把用户正在输入的内容盖掉。
                if wv.isLoading == false {
                    self?.urlText = url.absoluteString
                }
            }
        })
        observations.append(webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.canGoBack = wv.canGoBack }
        })
        observations.append(webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.canGoForward = wv.canGoForward }
        })
        observations.append(webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.isLoading = wv.isLoading }
        })
        observations.append(webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.estimatedProgress = wv.estimatedProgress }
        })

        // 加载失败时给出可读提示（代理不通是最常见原因）
        let errObs = NotificationCenter.default.addObserver(
            forName: .hinataLoadError, object: nil, queue: .main
        ) { [weak self] note in
            guard let source = note.userInfo?["source"] as? WKWebView,
                  source === self?.webView,
                  let error = note.object as? Error else { return }
            Task { @MainActor in
                let ns = error as NSError
                // 取消类错误不提示
                guard ns.code != NSURLErrorCancelled else { return }
                self?.errorText = Self.humanize(ns)
            }
        }
        errorObservers.append(errObs)
    }

    deinit {
        for o in errorObservers { NotificationCenter.default.removeObserver(o) }
    }

    /// 截取当前页面快照，供标签页总览网格显示（Safari 式）。
    /// 宽度压到 220pt：总览卡片就这么宽，全分辨率截图纯属浪费，
    /// 还拖慢截图本身（强制整页渲染）。
    func captureSnapshot() {
        guard webView.bounds.width > 0, webView.url != nil, !isLoading else { return }
        let cfg = WKSnapshotConfiguration()
        cfg.rect = webView.bounds
        cfg.snapshotWidth = 220
        webView.takeSnapshot(with: cfg) { [weak self] image, _ in
            guard let image else { return }
            self?.snapshot = image
        }
    }

    private static func humanize(_ error: NSError) -> String {
        switch error.code {
        case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost:
            return "连不上服务器 · 代理可能不通或已失效"
        case NSURLErrorTimedOut:
            return "连接超时 · 检查代理节点是否可用"
        case NSURLErrorNotConnectedToInternet:
            return "设备网络不通"
        case NSURLErrorSecureConnectionFailed,
             NSURLErrorServerCertificateUntrusted:
            return "TLS 握手失败 · 代理可能在做证书拦截"
        case NSURLErrorNetworkConnectionLost:
            return "连接中断 · 代理链路不稳定"
        default:
            return "加载失败（\(error.code)）"
        }
    }
}

// MARK: - 标签页状态持久化（退出重进恢复网址）

/// 每个环境上次打开着的标签页网址 + 选中的是第几个。
/// 退出环境再进来时恢复，不再每次都从起始页重开。
enum TabStateStore {
    private struct Saved: Codable {
        var urls: [String]
        var selected: Int
    }

    private static func key(_ id: UUID) -> String { "hinata.tabstate." + id.uuidString }

    static func save(profileID: UUID, urls: [String], selected: Int) {
        let s = Saved(urls: urls, selected: selected)
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: key(profileID))
        }
    }

    static func load(profileID: UUID) -> (urls: [String], selected: Int)? {
        guard let data = UserDefaults.standard.data(forKey: key(profileID)),
              let s = try? JSONDecoder().decode(Saved.self, from: data) else { return nil }
        return (s.urls, s.selected)
    }

    static func clear(profileID: UUID) {
        UserDefaults.standard.removeObject(forKey: key(profileID))
    }
}

// MARK: - 环境会话（多标签）

/// 一个环境的所有标签页。所有标签共享：
///  - 同一个 WKWebsiteDataStore(forIdentifier: profile.id)
///  - 同一套指纹注入脚本
///  - 同一个 User-Agent
///  - 同一个代理配置
@MainActor
final class BrowserSession: ObservableObject {
    let profile: BrowserProfile
    let geo: GeoResult?
    let configuration: WKWebViewConfiguration
    let formStore = FormSnapshotStore()

    @Published var tabs: [TabSession] = []
    @Published var selectedTabID: UUID? = nil
    @Published var showTabSwitcher = false

    init(profile: BrowserProfile, geo: GeoResult?) {
        self.profile = profile
        self.geo = geo

        let config = WKWebViewConfiguration()
        // 页面视频不许自己动（Mitchell 2026-12-03 报：打开页面视频
        // 自己就打开了）：此前配置里没写媒体策略，走 WebKit 默认——
        // 允许自动播放，且 iPhone 上默认不许内联播放，视频一播就被
        // 系统播放器全屏接管，看着就是「视频自动打开」。改为：音视频
        // 都必须用户点一下才播；点开后在页面里内联播，不全屏接管。
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsInlineMediaPlayback = true
        // 每环境独立进程池：WebKit 的网页进程在启动时定下请求头语言
        // （Accept-Language 取进程启动时的 AppleLanguages），默认共享
        // 进程池会跨环境复用旧进程——真机实证：东京环境开过之后，
        // 加拿大环境的请求头语言还停在日语。独立池保证每环境新进程，
        // 读到本环境刚写好的语言。
        config.processPool = WKProcessPool()
        let store = WKWebsiteDataStore(forIdentifier: profile.id)

        // 代理挂在该环境专属的 dataStore 上：该环境所有标签页都走它
        // （iOS 17+ HTTPS 实测生效；明文 HTTP 在 iOS 26 前绕过；WebRTC UDP 不走代理）
        if profile.proxyType != .none,
           !profile.proxyHost.isEmpty,
           profile.proxyPort > 0,
           let port = NWEndpoint.Port(rawValue: UInt16(clamping: profile.proxyPort)) {
            let endpoint = NWEndpoint.hostPort(
                host: NWEndpoint.Host(profile.proxyHost), port: port)
            var proxy: ProxyConfiguration
            switch profile.proxyType {
            case .socks5:
                proxy = ProxyConfiguration(socksv5Proxy: endpoint)
            case .http, .none:
                proxy = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
            }
            if !profile.proxyUser.isEmpty {
                proxy.applyCredential(username: profile.proxyUser, password: profile.proxyPass)
            }
            // 代理挂了直接打不开页面，绝不静默直连泄漏真实 IP
            proxy.allowFailover = false
            store.proxyConfigurations = [proxy]
        }
        config.websiteDataStore = store

        config.userContentController.add(FormMessageHandler(store: formStore), name: "hbForm")

        // 指纹栈（AdsPower 式模块组合，2026-12-03 起取代 AdsPower 引擎）：
        // 一次注入、文档开始、所有 frame；每条标签页共用同一份配置。
        // 定位坐标（AdsPower 的 geolocationMode）：off = 不给坐标且
        // 脚本层一律拒绝定位请求；manual = 只用环境里手动填的坐标
        // （没填则无坐标）；follow = 手动填的优先，其次出口 IP 定位。
        let geoLat: Double?
        let geoLon: Double?
        if profile.geoMode == "off" {
            geoLat = nil; geoLon = nil
        } else if let la = profile.geoLatitude, let lo = profile.geoLongitude {
            geoLat = la; geoLon = lo
        } else if profile.geoMode == "manual" {
            geoLat = nil; geoLon = nil
        } else {
            geoLat = geo?.latitude; geoLon = geo?.longitude
        }
        let langScript = WKUserScript(
            source: FingerprintScript.languageLayer(
                language: profile.locale ?? profile.language, seed: profile.seed,
                acceptLanguage: profile.acceptLanguageHeader, timezone: profile.timezoneID,
                webglVendor: profile.webGLVendor, webglRenderer: profile.webGLRenderer,
                platform: profile.platform, hardwareConcurrency: profile.hardwareConcurrency,
                deviceMemory: profile.deviceMemory, screenWidth: profile.screenWidth,
                screenHeight: profile.screenHeight, devicePixelRatio: profile.devicePixelRatio,
                webrtcMode: profile.webrtcMode, webrtcIP: geo?.ip ?? "",
                geoLatitude: geoLat, geoLongitude: geoLon,
                doNotTrack: profile.doNotTrack, cameraURL: profile.cameraVideoURL ?? "",
                canvasID: profile.canvasNoiseID, audioID: profile.audioNoiseID,
                rectsID: profile.rectsNoiseID, webglID: profile.webglNoiseID,
                speechEnabled: profile.speechEnabled, screenAuto: profile.screenAuto,
                webGLSpoof: profile.webGLSpoof, canvasNoise: profile.canvasNoise,
                audioNoise: profile.audioNoise,
                mediaSpoof: profile.mediaDevicesSpoof,
                geoOff: profile.geoMode == "off"),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false)
        config.userContentController.addUserScript(langScript)

        // 表单捕获：独立脚本（字段经消息处理器直送原生侧存储）
        let formScript = WKUserScript(
            source: FingerprintScript.formCaptureSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false)
        config.userContentController.addUserScript(formScript)


        // UA 是配置级，所有标签页统一
        config.applicationNameForUserAgent = ""
        self.configuration = config

        // 环境 Cookies（AdsPower 的 cookies 字段）：编辑器里粘贴的
        // JSON 数组在开环境时注入本环境的数据存储，赶在首个标签
        // 加载前发出设置（存储队列顺序处理，尽力而为）。
        if !profile.cookiesText.isEmpty {
            Self.applyCookies(profile.cookiesText, to: store)
        }

        // 恢复上次退出时打开着的标签页；没有记录才开起始页。
        // 恢复的标签只记网址不加载，只加载选中的那个——全加载会卡半天（Safari 也是懒恢复）。
        if let saved = TabStateStore.load(profileID: profile.id), !saved.urls.isEmpty {
            var created: [TabSession] = []
            for u in saved.urls { created.append(newTabDeferred(url: u)) }
            let idx = min(max(saved.selected, 0), created.count - 1)
            selectedTabID = created[idx].id
            if let pending = created[idx].pendingURL {
                created[idx].pendingURL = nil
                load(pending, in: created[idx])
            }
        } else {
            newTab(url: profile.startURL)
            // 首次打开时额外打开的标签页（AdsPower openfbTabs 的等价物）：
            // 只建标签不加载，点开才加载（与恢复标签的懒加载一致）。
            for extra in profile.extraStartURLs where !extra.isEmpty {
                _ = newTabDeferred(url: extra)
            }
        }
    }

    /// 解析并注入环境 Cookies：JSON 数组，每项
    /// {name, value, domain, path?, expires?/expirationDate?, secure?,
    /// httpOnly?}（Cookie-Editor / AdsPower 导出格式）。缺 name/value/
    /// domain 的项跳过；解析整体失败就什么都不做。
    static func applyCookies(_ text: String, to store: WKWebsiteDataStore) {
        guard let data = text.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data),
              let items = raw as? [[String: Any]] else { return }
        for item in items {
            guard let name = item["name"] as? String, !name.isEmpty,
                  let value = item["value"] as? String,
                  let domain = item["domain"] as? String, !domain.isEmpty
            else { continue }
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: name,
                .value: value,
                .domain: domain,
                .path: (item["path"] as? String) ?? "/",
            ]
            if let exp = (item["expires"] as? NSNumber) ?? (item["expirationDate"] as? NSNumber) {
                props[.expires] = Date(timeIntervalSince1970: exp.doubleValue)
            }
            if let secure = item["secure"] as? Bool, secure {
                props[.secure] = "TRUE"
            }
            if let cookie = HTTPCookie(properties: props) {
                store.httpCookieStore.setCookie(cookie)
            }
        }
    }

    /// 把当前标签页网址存下来，供下次打开本环境时恢复。
    /// 空白页不存；一个可存的都没有就清掉记录（下次开起始页）。
    func persistTabs() {
        // 按标签 id 定位选中索引：被跳过的标签不再让后面的索引整体错位，
        // 恢复时停在退出前看的那个标签上。
        var entries: [(id: UUID, url: String)] = []
        for tab in tabs {
            guard let u = tab.webView.url?.absoluteString ?? tab.pendingURL,
                  !u.isEmpty, u != "about:blank" else { continue }
            entries.append((tab.id, u))
        }
        if entries.isEmpty {
            TabStateStore.clear(profileID: profile.id)
        } else {
            let selected = entries.firstIndex { $0.id == selectedTabID } ?? 0
            TabStateStore.save(profileID: profile.id, urls: entries.map { $0.url }, selected: selected)
        }
    }

    var selectedTab: TabSession? {
        tabs.first { $0.id == selectedTabID } ?? tabs.first
    }

    /// 打开标签页总览前补一次快照：只截当前标签且仅当它还没有。
    /// 其余标签的快照在切换离开时就截好了（见 select）。旧实现打开
    /// 总览时逐个截全部标签——每个都要强制整页渲染一遍，标签一多
    /// 打开就卡，快照逐个回填还连环触发网格重绘（Mitchell 2026-12-03
    /// 报：管理页启动太慢、还关不掉）。
    func captureAllSnapshots() {
        if let t = selectedTab, t.snapshot == nil { t.captureSnapshot() }
    }

    var acceptLanguage: String { profile.acceptLanguageHeader }

    // MARK: 标签管理

    @discardableResult
    func newTab(url: String? = nil) -> TabSession {
        let tab = TabSession(configuration: configuration)
        tab.webView.customUserAgent = profile.userAgent
        tab.webView.navigationDelegate = TabNavigationProxy.shared
        tab.webView.uiDelegate = TabNavigationProxy.shared
        TabNavigationProxy.shared.register(tab: tab, acceptLanguage: acceptLanguage, formStore: formStore, doNotTrack: profile.doNotTrack)
        tabs.append(tab)
        selectedTabID = tab.id
        if let url, !url.isEmpty { load(url, in: tab) }
        persistTabs()
        return tab
    }

    /// 只建标签不加载（恢复专用）：记下网址，切过去时才加载。
    @discardableResult
    func newTabDeferred(url: String) -> TabSession {
        let tab = TabSession(configuration: configuration)
        tab.webView.customUserAgent = profile.userAgent
        tab.webView.navigationDelegate = TabNavigationProxy.shared
        tab.webView.uiDelegate = TabNavigationProxy.shared
        TabNavigationProxy.shared.register(tab: tab, acceptLanguage: acceptLanguage, formStore: formStore, doNotTrack: profile.doNotTrack)
        tab.pendingURL = url
        tab.urlText = url
        tabs.append(tab)
        return tab
    }

    /// 选中标签；没加载过的这时才加载。离开一个标签时顺手给它截
    /// 快照（它还显示在屏幕上，截图最便宜），总览就不用现截了。
    func select(_ tab: TabSession) {
        if let cur = selectedTab, cur.id != tab.id { cur.captureSnapshot() }
        selectedTabID = tab.id
        if let pending = tab.pendingURL {
            tab.pendingURL = nil
            load(pending, in: tab)
        }
        persistTabs()
    }

    func closeTab(_ tab: TabSession) {
        TabNavigationProxy.shared.unregister(tab: tab)
        tabs.removeAll { $0.id == tab.id }
        tab.webView.stopLoading()
        tab.webView.removeFromSuperview()
        if selectedTabID == tab.id {
            selectedTabID = tabs.last?.id
        }
        if tabs.isEmpty { newTab(url: "about:blank") }
        persistTabs()
    }

    func closeAll() {
        for t in tabs { TabNavigationProxy.shared.unregister(tab: t) }
        tabs.forEach { $0.webView.stopLoading() }
        tabs = []
        TabStateStore.clear(profileID: profile.id)
        newTab(url: "about:blank")
    }

    // MARK: 导航

    func load(_ raw: String, in tab: TabSession? = nil) {
        guard let target = tab ?? selectedTab else { return }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        if !text.hasPrefix("http://") && !text.hasPrefix("https://")
            && !text.hasPrefix("about:") && !text.hasPrefix("file:") {
            if text.contains(".") && !text.contains(" ") {
                text = "https://" + text
            } else {
                let q = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
                text = "https://duckduckgo.com/?q=" + q
            }
        }
        guard let url = URL(string: text) else { return }
        var request = URLRequest(url: url)
        request.setValue(acceptLanguage, forHTTPHeaderField: "Accept-Language")
        if profile.doNotTrack { request.setValue("1", forHTTPHeaderField: "DNT") }
        target.webView.load(request)
        // 导航目标先记下来：页面还没加载完就退出，重进也能恢复到这个网址
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.persistTabs()
        }
    }

    func loadInNewTab(_ url: String) {
        newTab(url: url)
    }

    func clearData() async {
        let store = configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await store.removeData(ofTypes: types, modifiedSince: Date(timeIntervalSince1970: 0))
        TabStateStore.clear(profileID: profile.id)
        closeAll()
        // closeAll 内部已新建一个空白标签，把起始页装进它即可，
        // 不再多建一个（此前清完数据会多出一个空白标签）。
        if let tab = selectedTab { load(profile.startURL, in: tab) }
    }

    /// 指纹检测页（对标 AdsPower 的内置检测）
    static let detectorURLs: [(String, String)] = [
        ("ip.sb 查出口 IP", "https://ip.sb"),
        ("BrowserScan 指纹检测", "https://www.browserscan.net/"),
        ("CreepJS 深度检测", "https://abrahamjuliot.github.io/creepjs/"),
        ("BrowserLeaks Canvas", "https://browserleaks.com/canvas"),
        ("BrowserLeaks WebGL", "https://browserleaks.com/webgl"),
        ("BrowserLeaks WebRTC", "https://browserleaks.com/webrtc"),
        ("Pixelscan", "https://pixelscan.net/")
    ]
}

// MARK: - 导航代理

/// WKWebView 的 navigationDelegate 只能有一个，多标签页需要转发。
/// 这个单例维护 tab -> 协调器的映射，同时负责 Accept-Language 强制对齐。
final class TabNavigationProxy: NSObject, WKNavigationDelegate, WKUIDelegate {

    static let shared = TabNavigationProxy()

    private var acceptLanguages: [UUID: String] = [:]
    private var doNotTracks: [UUID: Bool] = [:]
    private var formStores: [UUID: FormSnapshotStore] = [:]
    private var tabIDs: [ObjectIdentifier: UUID] = [:]

    func register(tab: TabSession, acceptLanguage: String, formStore: FormSnapshotStore, doNotTrack: Bool = false) {
        // Keyed by the WEBVIEW: decidePolicy only ever sees the webView,
        // so the lookup key must be ObjectIdentifier(webView). (v2 keyed
        // by the TabSession object — the lookup never matched and the
        // whole Accept-Language enforcement silently never ran.)
        let key = ObjectIdentifier(tab.webView)
        tabIDs[key] = tab.id
        acceptLanguages[tab.id] = acceptLanguage
        formStores[tab.id] = formStore
        doNotTracks[tab.id] = doNotTrack
    }

    func unregisterAll(_ tabs: [TabSession]) {
        for t in tabs { unregister(tab: t) }
    }

    func unregister(tab: TabSession) {
        let key = ObjectIdentifier(tab.webView)
        if let id = tabIDs[key] {
            acceptLanguages.removeValue(forKey: id)
            formStores.removeValue(forKey: id)
            doNotTracks.removeValue(forKey: id)
        }
        tabIDs.removeValue(forKey: key)
    }

    private func formStore(for webView: WKWebView) -> FormSnapshotStore? {
        guard let id = tabIDs[ObjectIdentifier(webView)] else { return nil }
        return formStores[id]
    }

    private func dnt(for webView: WKWebView) -> Bool {
        guard let id = tabIDs[ObjectIdentifier(webView)] else { return false }
        return doNotTracks[id] ?? false
    }

    private func language(for webView: WKWebView) -> String? {
        guard let id = tabIDs[ObjectIdentifier(webView)] else { return nil }
        return acceptLanguages[id]
    }

    // MARK: 导航策略

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let expected = language(for: webView),
              !expected.isEmpty,
              navigationAction.targetFrame?.isMainFrame == true,
              let url = navigationAction.request.url,
              url.scheme == "http" || url.scheme == "https",
              navigationAction.request.value(forHTTPHeaderField: "Accept-Language") != expected
        else {
            decisionHandler(.allow)
            return
        }
        let request = navigationAction.request
        let method = request.httpMethod ?? "GET"

        // GET：撤销后用正确头重发
        if method == "GET" {
            decisionHandler(.cancel)
            var fixed = request
            fixed.setValue(expected, forHTTPHeaderField: "Accept-Language")
            if dnt(for: webView) { fixed.setValue("1", forHTTPHeaderField: "DNT") }
            webView.load(fixed)
            return
        }

        // POST：WebKit 不暴露 body，读注入脚本留下的快照原样重发，字段一份不少
        guard method == "POST" else {
            decisionHandler(.allow)
            return
        }
        // Snapshot lives on the native side (posted by the injected
        // script at submit time via WKScriptMessageHandler). It must be
        // fresh, file-free, and its form action must match this
        // navigation's URL, so a snapshot from a different form on the
        // same page is never replayed to the wrong endpoint.
        let store = formStore(for: webView)
        guard let form = store?.latest,
              (form["hasFile"] as? Bool) == false,
              let ts = (form["ts"] as? NSNumber)?.doubleValue,
              Date().timeIntervalSince1970 * 1000 - ts < 15000,
              let rawFields = form["fields"] as? [[Any]],
              Self.actionMatches(form["action"] as? String, url)
        else {
            decisionHandler(.allow)
            return
        }
        _ = store?.consume()
        let pageURL = webView.url
        do {
            let fields: [(String, String)] = rawFields.compactMap { pair in
                guard pair.count == 2,
                      let k = pair[0] as? String,
                      let v = pair[1] as? String else { return nil }
                return (k, v)
            }
            decisionHandler(.cancel)
            var fixed = URLRequest(url: url)
            fixed.httpMethod = "POST"
            fixed.setValue(expected, forHTTPHeaderField: "Accept-Language")
            if dnt(for: webView) { fixed.setValue("1", forHTTPHeaderField: "DNT") }
            let enctype = (form["enctype"] as? String) ?? "application/x-www-form-urlencoded"
            if enctype.contains("multipart") {
                let boundary = "----HinataFormBoundary" + UUID().uuidString
                    .replacingOccurrences(of: "-", with: "")
                var body = ""
                for (k, v) in fields {
                    body += "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n"
                }
                body += "--\(boundary)--\r\n"
                fixed.httpBody = body.data(using: .utf8)
                fixed.setValue("multipart/form-data; boundary=\(boundary)",
                               forHTTPHeaderField: "Content-Type")
            } else {
                let body = fields.map { Self.formEncode($0.0) + "=" + Self.formEncode($0.1) }
                    .joined(separator: "&")
                fixed.httpBody = body.data(using: .utf8)
                fixed.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            }
            if let pageURL {
                fixed.setValue(pageURL.absoluteString, forHTTPHeaderField: "Referer")
                if let scheme = pageURL.scheme, let host = pageURL.host {
                    let port = pageURL.port.map { ":\($0)" } ?? ""
                    fixed.setValue("\(scheme)://\(host)\(port)", forHTTPHeaderField: "Origin")
                }
            }
            webView.load(fixed)
        }
    }

    /// The snapshot belongs to this navigation only when the form's
    /// action URL is the URL being navigated to (same scheme, host, port
    /// and path; the query may legitimately differ). An empty or
    /// unparseable action means the form submitted to its own page,
    /// which the freshness check already constrains.
    private static func actionMatches(_ action: String?, _ url: URL) -> Bool {
        guard let action, !action.isEmpty,
              let a = URL(string: action),
              let ah = a.host, let uh = url.host else { return true }
        return ah == uh
            && (a.scheme ?? "") == (url.scheme ?? "")
            && (a.port ?? defaultPort(a.scheme)) == (url.port ?? defaultPort(url.scheme))
            && a.path == url.path
    }

    private static func defaultPort(_ scheme: String?) -> Int? {
        switch scheme {
        case "https": return 443
        case "http": return 80
        default: return nil
        }
    }

    private static func formEncode(_ s: String) -> String {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._*")
        return (s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s)
            .replacingOccurrences(of: "%20", with: "+")
    }

    // MARK: target=_blank

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        // 让新窗口进入新标签页
        NotificationCenter.default.post(
            name: .hinataOpenNewTab,
            object: nil,
            userInfo: ["url": navigationAction.request.url?.absoluteString ?? "",
                       "source": webView])
        return nil
    }

    // MARK: 错误

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        NotificationCenter.default.post(name: .hinataLoadError, object: error,
                                        userInfo: ["source": webView])
    }
}

extension Notification.Name {
    static let hinataOpenNewTab = Notification.Name("hinata.openNewTab")
    static let hinataLoadError = Notification.Name("hinata.loadError")
}

// MARK: - SwiftUI 包装

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}


