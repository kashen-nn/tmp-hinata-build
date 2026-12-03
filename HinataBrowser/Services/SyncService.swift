import Foundation

/// 多设备同步服务。
///
/// 与 AdsPower 的云端账号同步不同，这里走 **iCloud Drive**：
///  - 不经过任何第三方服务器，苹果加密信道传输
///  - 同一 Apple ID 的设备自动看到同一份 profiles
///  - 冲突用 lastUsedAt / createdAt 做时间戳合并（见 ProfileStore）
///
/// 需要在 Xcode 里开启：
///   Signing & Capabilities -> + Capability -> iCloud
///   勾选 "iCloud Documents"，容器可留默认（自动生成 iCloud.com.<bundleid>）
@MainActor
final class SyncService: ObservableObject {

    static let shared = SyncService()

    @Published var isEnabled: Bool = false
    @Published var lastSyncAt: Date? = nil
    @Published var statusText: String = "未开启"
    @Published var conflictCount: Int = 0

    /// iCloud 容器是否可用（SettingsView 用它决定同步开关是否可点）。
    /// 与 setEnabled 内部的可用性检查同一判据。
    var cloudAvailable: Bool {
        FileManager.default.url(forUbiquityContainerIdentifier: nil) != nil
    }

    private init() {
        isEnabled = UserDefaults.standard.bool(forKey: ProfileStore.iCloudKey)
        lastSyncAt = UserDefaults.standard.object(forKey: "hb.lastSyncAt") as? Date
        refreshStatus()
    }

    func refreshStatus() {
        let available = FileManager.default.url(forUbiquityContainerIdentifier: nil) != nil
        if !available {
            statusText = "iCloud 不可用（未登录或未开启 iCloud Drive）"
        } else if isEnabled {
            statusText = "已开启"
        } else {
            statusText = "已关闭"
        }
    }

    func setEnabled(_ on: Bool, store: ProfileStore) {
        isEnabled = on
        store.isCloudSyncEnabled = on
        if on {
            store.mergeFromCloud()
            lastSyncAt = Date()
            UserDefaults.standard.set(lastSyncAt, forKey: "hb.lastSyncAt")
        }
        refreshStatus()
    }

    func syncNow(store: ProfileStore) {
        store.mergeFromCloud()
        lastSyncAt = Date()
        UserDefaults.standard.set(lastSyncAt, forKey: "hb.lastSyncAt")
    }

    /// 云文件最后修改时间（用于展示"上次云端变更"）
    var cloudModifiedAt: Date? {
        guard let ubiquity = FileManager.default.url(forUbiquityContainerIdentifier: nil) else { return nil }
        let url = ubiquity.appendingPathComponent("Documents/hinata-profiles.json")
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return values?.contentModificationDate
    }
}
