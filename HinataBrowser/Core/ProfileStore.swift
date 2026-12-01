import Foundation
import WebKit
import Combine

/// 环境仓库：本地 JSON 持久化 + iCloud 同步 + 批量操作。
///
/// 冲突处理：按 lastUsedAt / createdAt 时间戳合并，而不是简单覆盖。
/// 注意：本类整体 @MainActor，所有磁盘写入都在主线程串行执行，
/// 配置文件很小（几十 KB），不会造成卡顿。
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
    private let cloudFileURL: URL?
    private var cloudObserver: Any?

    /// 每次变更的递增版本，用于冲突判定
    private var localRevision: Int = 0

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        localFileURL = base.appendingPathComponent("profiles.json")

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

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = try? Data(contentsOf: localFileURL),
              let decoded = try? JSONDecoder().decode([BrowserProfile].self, from: data) else {
            profiles = []
            return
        }
        profiles = decoded.sorted { $0.createdAt < $1.createdAt }
        localRevision = UserDefaults.standard.integer(forKey: "hb.revision")
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        try? data.write(to: localFileURL, options: [.atomic])
        localRevision += 1
        UserDefaults.standard.set(localRevision, forKey: "hb.revision")
        if isCloudSyncEnabled { pushToCloud() }
    }

    // MARK: - iCloud 同步

    private func pushToCloud() {
        guard let url = cloudFileURL,
              let data = try? JSONEncoder().encode(profiles) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    /// 从 iCloud 拉取并与本地合并。
    /// 合并策略：同 id 取比较新的那条；另一侧独有的保留。
    func mergeFromCloud() {
        guard let url = cloudFileURL,
              let data = try? Data(contentsOf: url),
              let remote = try? JSONDecoder().decode([BrowserProfile].self, from: data) else { return }

        var byID = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
        for r in remote {
            if let local = byID[r.id] {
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
        // 合并结果需要落盘（didSet 被 isLoading 挡住了），这里显式写一次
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

    func add(_ profile: BrowserProfile) {
        profiles.append(profile)
    }

    /// 新建一个「全新设备」环境（Octo 式：一条命令生成自洽的新指纹）
    @discardableResult
    func addNewDevice(language: String? = nil) -> BrowserProfile {
        var p = BrowserProfile()
        p.regenerateAsNewDevice(existing: profiles, language: language)
        p.name = "新设备 \(profiles.count + 1)"
        profiles.append(p)
        return p
    }

    func update(_ profile: BrowserProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[idx] = profile
    }

    /// 复制：换新 UUID = 全新隔离空间，不共享 Cookie。
    ///
    /// 关键差异（v2.1）：副本**同时重生成机型组合**，而不只是换 UUID。
    /// 仅换 UUID 时指纹种子变了、但屏幕/机型/语言没变，
    /// 平台上会表现为「同款手机 + 同语言 + 同分辨率」的又一例 ——
    /// 在批量注册场景是最强的聚类信号。
    func duplicate(_ profile: BrowserProfile) -> BrowserProfile {
        var copy = profile
        copy.id = UUID()
        copy.name = profile.name + " 副本"
        copy.lastUsedAt = nil
        copy.createdAt = Date()
        copy.lastExitIP = ""
        copy.lastExitCountry = ""
        copy.lastExitCity = ""
        copy.regenerateAsNewDevice(existing: profiles)
        profiles.append(copy)
        return copy
    }

    func delete(_ profile: BrowserProfile) {
        profiles.removeAll { $0.id == profile.id }
        WKWebsiteDataStore.remove(forIdentifier: profile.id) { _ in }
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
    }

    // MARK: - 批量操作

    func deleteAll(_ ids: Set<UUID>) {
        for id in ids {
            WKWebsiteDataStore.remove(forIdentifier: id) { _ in }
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

    /// 导入前先备份导出格式，自动识别自己的 JSON 或 Octo 的格式。
    @discardableResult
    func importData(_ data: Data) -> (count: Int, source: String) {
        // 先试自家格式
        if let decoded = try? JSONDecoder().decode([BrowserProfile].self, from: data) {
            var count = 0
            for var p in decoded {
                if profiles.contains(where: { $0.id == p.id }) { p.id = UUID() }
                profiles.append(p)
                count += 1
            }
            return (count, "HinataBrowser")
        }
        // 再试 Octo 格式（可能是数组，也可能包一层 data）
        if let octo = try? JSONDecoder().decode([OctoProfileDTO].self, from: data) {
            for dto in octo { profiles.append(dto.toProfile()) }
            return (octo.count, "Octo Browser")
        }
        struct Wrapper: Decodable { var data: [OctoProfileDTO]? }
        if let wrapper = try? JSONDecoder().decode(Wrapper.self, from: data),
           let list = wrapper.data {
            for dto in list { profiles.append(dto.toProfile()) }
            return (list.count, "Octo Browser")
        }
        return (0, "")
    }
}
