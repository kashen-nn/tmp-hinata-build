import SwiftUI

@main
struct HinataBrowserApp: App {
    @StateObject private var router = AppRouter()
    @StateObject private var automation = AutomationRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    /// 外观（AdsPower AppRootView 的 storedColorScheme 对应物）：
    /// system 跟随系统 / light 浅色 / dark 深色，设置页可改。
    @AppStorage("hinata.appearance") private var appearance = "system"

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(router)
                .preferredColorScheme(colorScheme)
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

