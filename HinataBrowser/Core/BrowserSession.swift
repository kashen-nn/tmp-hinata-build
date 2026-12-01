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

    private var observations: [NSKeyValueObservation] = []
    private var errorObservers: [NSObjectProtocol] = []

    init(configuration: WKWebViewConfiguration) {
        let wv = WKWebView(frame: .zero, configuration: configuration)
        wv.allowsBackForwardNavigationGestures = true
        wv.allowsLinkPreview = true
        self.webView = wv
        observe()
    }

    private func observe() {
        observations.append(webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in
                self?.title = (wv.title?.isEmpty == false ? wv.title! : (wv.url?.host ?? "新标签页"))
            }
        })
        observations.append(webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in
                guard let url = wv.url else { return }
                if self?.urlText.isEmpty != false || wv.isLoading == false {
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

        // 指纹脚本：每条标签页都会注入（同一份配置，天然一致）
        let script = WKUserScript(
            source: FingerprintScript.source(for: profile, geo: geo),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false)
        config.userContentController.addUserScript(script)

        // UA 是配置级，所有标签页统一
        config.applicationNameForUserAgent = ""
        self.configuration = config

        newTab(url: profile.startURL)
    }

    var selectedTab: TabSession? {
        tabs.first { $0.id == selectedTabID } ?? tabs.first
    }

    var acceptLanguage: String { profile.acceptLanguageHeader }

    // MARK: 标签管理

    @discardableResult
    func newTab(url: String? = nil) -> TabSession {
        let tab = TabSession(configuration: configuration)
        tab.webView.customUserAgent = profile.userAgent
        tab.webView.navigationDelegate = TabNavigationProxy.shared
        tab.webView.uiDelegate = TabNavigationProxy.shared
        TabNavigationProxy.shared.register(tab: tab, acceptLanguage: acceptLanguage, formStore: formStore)
        tabs.append(tab)
        selectedTabID = tab.id
        if let url, !url.isEmpty { load(url, in: tab) }
        return tab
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
    }

    func closeAll() {
        for t in tabs { TabNavigationProxy.shared.unregister(tab: t) }
        tabs.forEach { $0.webView.stopLoading() }
        tabs = []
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
        target.webView.load(request)
    }

    func loadInNewTab(_ url: String) {
        newTab(url: url)
    }

    func clearData() async {
        let store = configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await store.removeData(ofTypes: types, modifiedSince: Date(timeIntervalSince1970: 0))
        closeAll()
        newTab(url: profile.startURL)
    }

    /// 指纹检测页（对标 Octo 的内置检测）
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
    private var formStores: [UUID: FormSnapshotStore] = [:]
    private var tabIDs: [ObjectIdentifier: UUID] = [:]

    func register(tab: TabSession, acceptLanguage: String, formStore: FormSnapshotStore) {
        // Keyed by the WEBVIEW: decidePolicy only ever sees the webView,
        // so the lookup key must be ObjectIdentifier(webView). (v2 keyed
        // by the TabSession object — the lookup never matched and the
        // whole Accept-Language enforcement silently never ran.)
        let key = ObjectIdentifier(tab.webView)
        tabIDs[key] = tab.id
        acceptLanguages[tab.id] = acceptLanguage
        formStores[tab.id] = formStore
    }

    func unregister(tab: TabSession) {
        let key = ObjectIdentifier(tab.webView)
        if let id = tabIDs[key] {
            acceptLanguages.removeValue(forKey: id)
            formStores.removeValue(forKey: id)
        }
        tabIDs.removeValue(forKey: key)
    }

    private func formStore(for webView: WKWebView) -> FormSnapshotStore? {
        guard let id = tabIDs[ObjectIdentifier(webView)] else { return nil }
        return formStores[id]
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
