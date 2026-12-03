import Foundation

/// 自动化接口。
///
/// iOS 上无法跑 Selenium/Puppeteer（没有本地 HTTP 服务、没有 WebDriver），
/// 所以这里做的是「等价可达的那部分」：
///
///  - **URL Scheme**：`hinatabrowser://open?profile=名称或UUID&url=https://...`
///    可从快捷指令、其他 App、Safari 书签直接唤起。
///  - **快捷指令（App Intents）**：见 AutoIntents.swift，可被「快捷指令」App
///    编排成批次任务，这是 iOS 上最接近脚本化的做法。
///  - **批量清单**：把一串"环境 + URL"存成任务清单，一键依次打开，
///    适合小号养号的固定动作（先查IP → 再登账号 → 再检查风控）。
///
/// 与 AdsPower 的 Local API 的差距要说清楚：AdsPower 能拿到页面 DOM、执行任意 JS
/// 并取回结果；iOS 沙箱内跨 App 做不到。这里只能做到"打开与编排"，
/// 页面内操作请用快捷指令的「在网页上运行 JavaScript」配合 Safari 完成。
@MainActor
final class AutomationRouter: ObservableObject {

    static let shared = AutomationRouter()

    /// 待处理的外部唤起请求（App 启动或前台激活时消费）
    @Published var pendingOpen: PendingOpen? = nil

    struct PendingOpen: Identifiable, Equatable {
        let id = UUID()
        var profileName: String?
        var profileID: String?
        var url: String?
        var newTab: Bool = false
        var waitForGeo: Bool = true
    }

    /// 处理 `hinatabrowser://` 链接
    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "hinatabrowser" else { return false }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        func value(_ key: String) -> String? {
            items.first { $0.name == key }?.value?.removingPercentEncoding
        }

        switch url.host?.lowercased() {
        case "open":
            var req = PendingOpen()
            req.profileName = value("profile") ?? value("name")
            req.profileID = value("id")
            req.url = value("url")
            req.newTab = (value("newtab") ?? "") == "1"
            req.waitForGeo = (value("geo") ?? "1") != "0"
            pendingOpen = req
            return true

        case "batch":
            // hinatabrowser://batch?profiles=A,B,C&url=https://ip.sb
            let names = (value("profiles") ?? "")
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if let first = names.first {
                var req = PendingOpen()
                req.profileName = first
                req.url = value("url")
                pendingOpen = req
                // 其余排队，由 UI 层依次处理
                queued = Array(names.dropFirst()).map { name in
                    PendingOpen(profileName: name, url: value("url"))
                }
            }
            return true

        default:
            return false
        }
    }

    /// 批量队列（UI 层逐个消费）
    @Published var queued: [PendingOpen] = []

    func popNext() -> PendingOpen? {
        guard !queued.isEmpty else { return nil }
        return queued.removeFirst()
    }

    // MARK: - 批量任务清单

    /// 一条批处理步骤：在某个环境里打开某个地址
    struct BatchStep: Identifiable, Codable, Equatable {
        var id = UUID()
        var profileName: String = ""
        var url: String = "https://ip.sb"
        var note: String = ""
    }

    /// 一套批处理方案
    struct BatchPlan: Identifiable, Codable, Equatable {
        var id = UUID()
        var name: String = "新方案"
        var steps: [BatchStep] = []
        var createdAt: Date = Date()

        static let keys = "hb.batchPlans"
    }

    @Published var plans: [BatchPlan] = [] {
        didSet { persist() }
    }

    init() { load() }

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let decoded = try? JSONDecoder().decode([BatchPlan].self, from: data) else { return }
        plans = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(plans) else { return }
        try? data.write(to: Self.fileURL, options: [.atomic])
    }

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("batch-plans.json")
    }

    // MARK: - 内置模板

    /// 小号养号的常用流程模板
    static let templatePlans: [BatchPlan] = [
        BatchPlan(name: "开号前体检", steps: [
            BatchStep(profileName: "", url: "https://ip.sb", note: "确认出口 IP 与预期国家一致"),
            BatchStep(profileName: "", url: "https://www.browserscan.net/", note: "看指纹一致性评分"),
            BatchStep(profileName: "", url: "https://browserleaks.com/webrtc", note: "确认 WebRTC 未泄漏真实 IP")
        ]),
        BatchPlan(name: "日常养号", steps: [
            BatchStep(profileName: "", url: "https://ip.sb", note: "先确认出口"),
            BatchStep(profileName: "", url: "", note: "在下方填入你的目标站点")
        ])
    ]
}
