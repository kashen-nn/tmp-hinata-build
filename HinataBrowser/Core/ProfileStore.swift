import Foundation
import WebKit
import Combine

/// 环境仓库：本地 JSON 持久化 + iCloud 同步 + 批量操作。
///
/// 与 v1 的区别：
///  - 冲突处理：按 lastModified 时间戳合并，而不是简单覆盖
///  - 支持 iCloud Drive 同步（可选开关）
///  - 支持批量编辑 / 批量删除 / 批量移动分组
///  - 支持 AdsPower 格式导入
@MainActor
final class ProfileStore: ObservableObject {

    @Published var profiles: [BrowserProfile] = [] {
        didSet {
            guard !isLoading else { return }
            save()
        }
    }

    /// 同步开关对应的 UserDefaults key
    static let iCloudKey = "hb.icloudSync"

    private var isLoading = false
    private let localFileURL: URL
    private let backupFileURL: URL
    private let cloudFileURL: URL?
    private var cloudObserver: Any?

    /// 每次变更的递增版本，用于冲突判定
    private var localRevision: Int = 0

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        localFileURL = base.appendingPathComponent("profiles.json")
        backupFileURL = base.appendingPathComponent("profiles.backup.json")

        // iCloud Drive 容器（需在 Capabilities 里开启 iCloud Documents）
        if let ubiquity = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
            let dir = ubiquity.appendingPathComponent("Documents")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            cloudFileURL = dir.appendingPathComponent("hinata-profiles.json")
        } else {
            cloudFileURL = nil
        }

        load()
        if isCloudSyncEnabled { mergeFromCloud() }
        startCloudObserving()
    }

    var isCloudSyncEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.iCloudKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.iCloudKey)
            if newValue { mergeFromCloud() }
        }
    }

    var cloudAvailable: Bool { cloudFileURL != nil }

    // MARK: - 本地读写

    /// 容错解码：整表解码失败时逐条解，坏一条只丢一条，
    /// 不再出现「一个环境数据异常 = 全部环境消失」。
    static func decodeProfiles(from data: Data) -> [BrowserProfile]? {
        if let decoded = try? JSONDecoder().decode([BrowserProfile].self, from: data) {
            return decoded
        }
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }
        return raw.compactMap { obj in
            guard let d = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
            return try? JSONDecoder().decode(BrowserProfile.self, from: d)
        }
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = try? Data(contentsOf: localFileURL),
              let decoded = Self.decodeProfiles(from: data) else {
            profiles = []
            return
        }
        var migrated = decoded
        for i in migrated.indices { normalizeUserAgent(&migrated[i]) }
        profiles = migrated.sorted { $0.createdAt < $1.createdAt }
        // 一次性迁移（2026-12-03，Mitchell：「规则也全搬」）：既有环境统一
        // 切到 AdsPower 的默认规则——语言/时区跟随出口 IP；之后他可在
        // 编辑器里逐个关掉改回手动。只跑一次，不覆盖他之后的手动选择。
        if !UserDefaults.standard.bool(forKey: "hinata.autosV22") {
            for i in profiles.indices {
                profiles[i].langAuto = true
                profiles[i].tzAuto = true
            }
            UserDefaults.standard.set(true, forKey: "hinata.autosV22")
            save()
        }
        localRevision = UserDefaults.standard.integer(forKey: "hb.revision")
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        // 覆盖前先把旧文件存一份备份：万一新数据有问题，还有上一版可恢复。
        if let existing = try? Data(contentsOf: localFileURL), !existing.isEmpty {
            try? existing.write(to: backupFileURL, options: [.atomic])
        }
        // profiles 里有代理密码：本地文件开完整数据保护，锁屏时不可读。
        try? data.write(to: localFileURL, options: [.atomic, .completeFileProtection])
        localRevision += 1
        UserDefaults.standard.set(localRevision, forKey: "hb.revision")
        if isCloudSyncEnabled { pushToCloud() }
    }

    // MARK: - iCloud 同步

    private func pushToCloud() {
        guard let url = cloudFileURL,
              let data = try? JSONEncoder().encode(profiles) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }

    /// 从 iCloud 拉取并与本地合并。
    /// 合并策略：同 id 取 createdAt 较新的那条；另一侧独有的保留。
    func mergeFromCloud() {
        guard let url = cloudFileURL,
              let data = try? Data(contentsOf: url),
              let remote = Self.decodeProfiles(from: data) else { return }

        var byID = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
        for r in remote {
            if let local = byID[r.id] {
                // 用 lastUsedAt ?? createdAt 作为"新鲜度"
                let localStamp = local.lastUsedAt ?? local.createdAt
                let remoteStamp = r.lastUsedAt ?? r.createdAt
                if remoteStamp > localStamp { byID[r.id] = r }
            } else {
                byID[r.id] = r
            }
        }
        isLoading = true
        profiles = byID.values.sorted { $0.createdAt < $1.createdAt }
        isLoading = false
        save()
    }

    private func startCloudObserving() {
        guard cloudFileURL != nil else { return }
        cloudObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name.NSUbiquityIdentityDidChange,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.mergeFromCloud() }
        }
    }

    // MARK: - 增删改

    /// 每个环境一份自己的 UA：标准 UA 按环境种子重派生（环境内稳定、
    /// 跨环境不同），同时把旧版本存下来的 iOS 18 标准 UA 迁移到当前
    /// 引擎版本。用户手改过的 UA 不动。
    private func normalizeUserAgent(_ p: inout BrowserProfile) {
        guard DevicePreset.stockPreset(forUserAgent: p.userAgent) != nil else { return }
        let preset = DevicePreset.named(p.presetID)
        p.userAgent = preset.variantUserAgent(seed: p.seed)
    }

    func add(_ profile: BrowserProfile) {
        var p = profile
        normalizeUserAgent(&p)
        profiles.append(p)
    }

    func update(_ profile: BrowserProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[idx] = profile
    }

    /// 复制：换新 UUID = 全新隔离空间，不共享 Cookie。
    func duplicate(_ profile: BrowserProfile) -> BrowserProfile {
        var copy = profile
        copy.id = UUID()
        copy.name = profile.name + " 副本"
        copy.lastUsedAt = nil
        copy.createdAt = Date()
        copy.lastExitIP = ""
        copy.lastExitCountry = ""
        copy.lastExitCity = ""
        normalizeUserAgent(&copy)   // 新 UUID = 新种子 = 它自己的 UA
        profiles.append(copy)
        return copy
    }

    func delete(_ profile: BrowserProfile) {
        profiles.removeAll { $0.id == profile.id }
        Self.purgeWebsiteData(for: profile.id)
        TabStateStore.clear(profileID: profile.id)
        GeoService.clearCache(for: profile.id)
    }

    func touch(_ profile: BrowserProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[idx].lastUsedAt = Date()
    }

    func applyExitInfo(_ geo: GeoResult, to id: UUID) {
        guard let idx = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[idx].lastExitIP = geo.ip
        profiles[idx].lastExitCountry = geo.countryCode
        profiles[idx].lastExitCity = geo.city
        profiles[idx].lastDetectedLanguage = geo.language.isEmpty ? nil : geo.language
        profiles[idx].lastDetectedTimezone = geo.timezoneID.isEmpty ? nil : geo.timezoneID
        profiles[idx].lastDetectedCountry = geo.countryCode.isEmpty ? nil : geo.countryCode
        profiles[idx].lastDetectedRegion = geo.region.isEmpty ? nil : geo.region
        profiles[idx].lastDetectedCity = geo.city.isEmpty ? nil : geo.city
        profiles[idx].lastDetectedLatitude = geo.latitude
        profiles[idx].lastDetectedLongitude = geo.longitude
        // 只写出口展示信息。语言/时区是用户在环境里手动设的主要值，
        // 定位结果永不写回覆盖（2026-12-02 定；早先的写回正是旧版
        // 语言被出口污染、串环境的来源之一）。
    }

    // MARK: - 批量操作

    /// 清空某个环境的数据存储内容。
    /// 不能用 WKWebsiteDataStore.remove(forIdentifier:)：两份真机崩溃日志
    /// （2026-12-02 03:54 与 16:05）都锤实它在 LC 环境里会崩在 WebKit 自己的
    /// WebsiteDataStoreIO 线程（removeDataStoreWithIdentifierImpl 空指针）。
    /// 改走实例级 removeData —— 与 BrowserSession.clearData 同一条已验证路径。
    private static func purgeWebsiteData(for id: UUID) {
        let ds = WKWebsiteDataStore(forIdentifier: id)
        Task {
            await ds.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                modifiedSince: Date(timeIntervalSince1970: 0))
        }
    }

    func deleteAll(_ ids: Set<UUID>) {
        for id in ids {
            Self.purgeWebsiteData(for: id)
            TabStateStore.clear(profileID: id)
            GeoService.clearCache(for: id)
        }
        profiles.removeAll { ids.contains($0.id) }
    }

    func moveToGroup(_ ids: Set<UUID>, group: String) {
        for idx in profiles.indices where ids.contains(profiles[idx].id) {
            profiles[idx].group = group
        }
    }

    func setArchived(_ ids: Set<UUID>, archived: Bool) {
        for idx in profiles.indices where ids.contains(profiles[idx].id) {
            profiles[idx].archived = archived
        }
    }

    /// 批量设置代理（同一条代理应用到多个环境）
    func applyProxy(_ line: String, to ids: Set<UUID>) {
        for idx in profiles.indices where ids.contains(profiles[idx].id) {
            profiles[idx].parseProxyLine(line)
        }
    }

    /// 一键按机型重置指纹（换一套屏幕/内存参数但保留 UUID，种子不变）
    func rerollPreset(_ ids: Set<UUID>, presetID: String) {
        let preset = DevicePreset.named(presetID)
        for idx in profiles.indices where ids.contains(profiles[idx].id) {
            profiles[idx].applyPreset(preset)
        }
    }

    // MARK: - 导入导出

    func exportData() -> Data? {
        try? JSONEncoder().encode(profiles)
    }

    /// 导入：自动识别自己的 JSON 或 AdsPower 的格式。
    @discardableResult
    func importData(_ data: Data) -> (count: Int, source: String) {
        // 先试自家格式
        if let decoded = try? JSONDecoder().decode([BrowserProfile].self, from: data) {
            var count = 0
            for var p in decoded {
                if profiles.contains(where: { $0.id == p.id }) { p.id = UUID() }
                normalizeUserAgent(&p)
                profiles.append(p)
                count += 1
            }
            return (count, "HinataBrowser")
        }
        // 再试 AdsPower 格式（可能是数组，也可能包一层 data）
        if let ads = try? JSONDecoder().decode([AdsPowerProfileDTO].self, from: data) {
            for dto in ads { profiles.append(dto.toProfile()) }
            return (ads.count, "AdsPower")
        }
        struct Wrapper: Decodable { var data: [AdsPowerProfileDTO]? }
        if let wrapper = try? JSONDecoder().decode(Wrapper.self, from: data),
           let list = wrapper.data {
            for dto in list { profiles.append(dto.toProfile()) }
            return (list.count, "AdsPower")
        }
        return (0, "")
    }
}
