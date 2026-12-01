import SwiftUI
import WebKit
import Combine

// MARK: - 单个标签页

/// 一个标签页是一个独立 WKWebView，但**共享**同一 WebViewConfiguration
/// 里的 WKWebsiteDataStore —— 所以同环境的多个标签页 Cookie/存储互通，
/// 跨环境完全隔离。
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
    private var errorObserver: NSObjectProtocol?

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

        errorObserver = NotificationCenter.default.addObserver(
            forName: .hinataLoadError, object: nil, queue: .main
        ) { [weak self] note in
            guard let source = note.userInfo?["source"] as? WKWebView,
                  source === self?.webView,
                  let error = note.object as? Error else { return }
            Task { @MainActor in
                let ns = error as NSError
                guard ns.code != NSURLErrorCancelled else { return }
                self?.errorText = Self.humanize(ns)
            }
        }
    }

    deinit {
        if let errorObserver {
            NotificationCenter.default.removeObserver(errorObserver)
        }
    }

    private static func humanize(_ error: NSError) -> String {
        switch error.code {
        case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost:
            return "连不上服务器"
        case NSURLErrorTimedOut:
            return "连接超时"
        case NSURLErrorNotConnectedToInternet:
            return "设备网络不通"
        case NSURLErrorSecureConnectionFailed,
             NSURLErrorServerCertificateUntrusted:
            return "TLS 握手失败"
        case NSURLErrorNetworkConnectionLost:
            return "连接中断"
        default:
            return "加载失败（\(error.code)）"
        }
    }
}

// MARK: - 环境会话（多标签）

/// 一个环境的所有标签页。所有标签共享：
///  - 同一个 WKWebsiteDataStore(forIdentifier: profile.id)  ← 真正生效的隔离层
///  - 同一套指纹注入脚本
///  - 同一个 User-Agent
///
/// ⚠️ 关于代理：WKWebView 在 iOS 上 **不支持** 按实例配置代理。
///   WKWebsiteDataStore.proxyConfigurations 在 iOS 上被系统忽略。
///   （iOS 17+ 真正生效的是 URLSessionConfiguration.proxyConfigurations，
///     但 WebView 不走它；Octo 的做法是 native 层 URLSession 走代理取页 + TLS 改写。）
///   因此本 App 的代理字段仅用于：
///    - 记录用途（导出/导入、团队交接）
///    - 提示用户配合系统级代理或"分组后的专用网络"
///   真实 IP 隔离请使用 iOS 系统设置里的 Wi-Fi 代理，或按环境切换 VPN。
@MainActor
final class BrowserSession: ObservableObject {
    let profile: BrowserProfile
    let geo: GeoResult?
    let configuration: WKWebViewConfiguration

    @Published var tabs: [TabSession] = []
    @Published var selectedTabID: UUID? = nil
    @Published var showTabSwitcher = false

    init(profile: BrowserProfile, geo: GeoResult?) {
        self.profile = profile
        self.geo = geo

        let config = WKWebViewConfiguration()
        // 每个环境独立的数据容器：Cookie / localStorage / IndexedDB / 缓存全隔离
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: profile.id)

        // 指纹脚本：每条标签页都会注入（同一份配置，天然一致）
        let script = WKUserScript(
            source: FingerprintScript.source(for: profile, geo: geo),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false)
        config.userContentController.addUserScript(script)

        // allowInlineMediaPlayback 让部分站点的视频/登录流程更接近 Safari
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        self.configuration = config
    }

    /// 创建后必须调用一次：建首个标签页并开始加载
    func start() {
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
        TabNavigationProxy.shared.register(webView: tab.webView, acceptLanguage: acceptLanguage)
        tabs.append(tab)
        selectedTabID = tab.id
        if let url, !url.isEmpty { load(url, in: tab) }
        return tab
    }

    func closeTab(_ tab: TabSession) {
        TabNavigationProxy.shared.unregister(webView: tab.webView)
        tabs.removeAll { $0.id == tab.id }
        tab.webView.stopLoading()
        tab.webView.removeFromSuperview()
        if selectedTabID == tab.id {
            selectedTabID = tabs.last?.id
        }
        if tabs.isEmpty { newTab(url: "about:blank") }
    }

    func closeAll() {
        for t in tabs {
            TabNavigationProxy.shared.unregister(webView: t.webView)
            t.webView.stopLoading()
        }
        tabs = []
        newTab(url: "about:blank")
    }

    // MARK: 导航

    func load(_ raw: String, in tab: TabSession? = nil) {
        guard let target = tab ?? selectedTab else { return }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        if text == "about:blank" || text.hasPrefix("about:") || text.hasPrefix("file:") {
            if let url = URL(string: text) { target.webView.load(URLRequest(url: url)) }
            return
        }
        if !text.hasPrefix("http://") && !text.hasPrefix("https://") {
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

    /// 指纹检测页入口（对标 Octo 的内置检测）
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
final class TabNavigationProxy: NSObject, WKNavigationDelegate, WKUIDelegate {

    static let shared = TabNavigationProxy()

    private var acceptLanguages: [ObjectIdentifier: String] = [:]

    func register(webView: WKWebView, acceptLanguage: String) {
        acceptLanguages[ObjectIdentifier(webView)] = acceptLanguage
    }

    func unregister(webView: WKWebView) {
        acceptLanguages.removeValue(forKey: ObjectIdentifier(webView))
    }

    private func language(for webView: WKWebView) -> String? {
        acceptLanguages[ObjectIdentifier(webView)]
    }

    // MARK: 导航策略：强制 Accept-Language 对齐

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

        // POST：WebKit 不暴露 body，读注入脚本留下的快照原样重发
        guard method == "POST" else {
            decisionHandler(.allow)
            return
        }
        let pageURL = webView.url
        webView.evaluateJavaScript("JSON.stringify(window.__hbForm || null)") { result, _ in
            guard let json = result as? String,
                  let data = json.data(using: .utf8),
                  let form = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  (form["hasFile"] as? Bool) == false,
                  let ts = (form["ts"] as? NSNumber)?.doubleValue,
                  Date().timeIntervalSince1970 * 1000 - ts < 15000,
                  let rawFields = form["fields"] as? [[Any]]
            else {
                decisionHandler(.allow)
                return
            }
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
        NotificationCenter.default.post(
            name: .hinataOpenNewTab,
            object: nil,
            userInfo: ["url": navigationAction.request.url?.absoluteString ?? "",
                       "owner": webView])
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
