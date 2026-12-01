import Foundation
import AppIntents

/// App Intents：iOS 上最接近「自动化接口」的官方能力。
/// 可在「快捷指令」里编排，也可被 Siri / 聚焦 / 自动化触发。
///
/// 用法示例（快捷指令）：
///   1. 打开指定环境  -> 选环境名，可选 URL
///   2. 打开环境并查 IP
///   3. 按方案批量打开
@available(iOS 17.0, *)
struct OpenProfileIntent: AppIntent {
    static var title: LocalizedStringResource = "打开指纹浏览器环境"
    static var description = IntentDescription("按名称打开一个环境；可指定启动网址。")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "环境名称")
    var profileName: String

    @Parameter(title: "网址（可选）")
    var url: String?

    @Parameter(title: "新建标签页", default: false)
    var newTab: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("打开 \(\.$profileName)") {
            \.$url
            \.$newTab
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let router = await AutomationRouter.shared
        var req = AutomationRouter.PendingOpen()
        req.profileName = profileName
        req.url = url
        req.newTab = newTab
        await MainActor.run { router.pendingOpen = req }
        return .result(dialog: "正在打开环境「\(profileName)」")
    }
}

@available(iOS 17.0, *)
struct CheckExitIPIntent: AppIntent {
    static var title: LocalizedStringResource = "检查环境出口 IP"
    static var description = IntentDescription("在指定环境中打开 ip.sb，查看当前出口 IP 与国家。")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "环境名称")
    var profileName: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let router = await AutomationRouter.shared
        var req = AutomationRouter.PendingOpen()
        req.profileName = profileName
        req.url = "https://ip.sb"
        await MainActor.run { router.pendingOpen = req }
        return .result(dialog: "正在为「\(profileName)」检查出口 IP")
    }
}

@available(iOS 17.0, *)
struct BatchOpenIntent: AppIntent {
    static var title: LocalizedStringResource = "批量打开环境"
    static var description = IntentDescription("按逗号分隔的环境名依次打开，用于批量体检。")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "环境名称列表（逗号分隔）")
    var profileNames: String

    @Parameter(title: "统一打开的网址（可选）")
    var url: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let names = profileNames
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = names.first else {
            return .result(dialog: "没有可打开的环境")
        }
        let router = await AutomationRouter.shared
        await MainActor.run {
            var req = AutomationRouter.PendingOpen()
            req.profileName = first
            req.url = url
            router.pendingOpen = req
            router.queued = Array(names.dropFirst()).map {
                AutomationRouter.PendingOpen(profileName: $0, url: url)
            }
        }
        return .result(dialog: "开始批量打开 \(names.count) 个环境")
    }
}

@available(iOS 17.0, *)
struct HinataShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenProfileIntent(),
            phrases: [
                "用 \(.applicationName) 打开环境",
                "在 \(.applicationName) 里开个小号"
            ],
            shortTitle: "打开环境",
            systemImageName: "person.crop.rectangle.stack"
        )
        AppShortcut(
            intent: CheckExitIPIntent(),
            phrases: [
                "用 \(.applicationName) 查出口 IP"
            ],
            shortTitle: "查出口 IP",
            systemImageName: "network"
        )
        AppShortcut(
            intent: BatchOpenIntent(),
            phrases: [
                "用 \(.applicationName) 批量打开环境"
            ],
            shortTitle: "批量打开",
            systemImageName: "square.stack.3d.up"
        )
    }
}
