import SwiftUI

@main
struct HinataBrowserApp: App {
    // 全局唯一的仓库实例：多处 @StateObject 会互相覆盖，必须提在这里
    @StateObject private var store = ProfileStore()
    @StateObject private var router = AppRouter()
    @ObservedObject private var automation = AutomationRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(router)
                .onOpenURL { url in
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
