import SwiftUI

@main
struct HinataBrowserApp: App {
    @StateObject private var router = AppRouter()
    @StateObject private var automation = AutomationRouter.shared
    @Environment(\.scenePhase) private var scenePhase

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

