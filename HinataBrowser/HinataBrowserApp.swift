import SwiftUI

@main
struct HinataBrowserApp: App {
    @StateObject private var router = AppRouter()
    @StateObject private var automation = AutomationRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // 兜住上次会话的语言，避免页面 JS 用 fetch/XHR 发的请求语言错位
        if let saved = UserDefaults.standard.string(forKey: "hb.lastLanguage"), !saved.isEmpty {
            let short = String(saved.prefix(2))
            UserDefaults.standard.set([saved, short, "en-US"], forKey: "AppleLanguages")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(router)
                .onOpenURL { url in
                    // hinatabrowser:// 唤起
                    _ = automation.handle(url)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        SyncService.shared.refreshStatus()
                    }
                }
        }
    }
}
