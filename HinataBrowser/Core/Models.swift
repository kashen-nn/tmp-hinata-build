import Foundation

// MARK: - 代理

enum ProxyType: String, Codable, CaseIterable, Identifiable {
    case none = "直连"
    case http = "HTTP"
    case socks5 = "SOCKS5"
    var id: String { rawValue }
}

// MARK: - 机型预设

struct DevicePreset: Identifiable, Equatable {
    let id: String
    let name: String
    let userAgent: String
    let screenWidth: Int
    let screenHeight: Int
    let devicePixelRatio: Double
    let hardwareConcurrency: Int
    let deviceMemory: Int
    let webGLVendor: String
    let webGLRenderer: String
    /// 状态栏 + 底部安全区之外的可用高度差（availHeight = height - 这个值）。
    /// 真机上 availHeight 小于 height，两者相等本身就是破绽。
    let availInset: Int
    /// 该机型的系统版本（用于 UA 与 Intl 的一致性；保持 18_x 区间）
    let osVersion: String

    /// ⚠️ 真机数据说明：
    ///  - deviceMemory 在 iOS WebKit 上恒为 **4**（WebKit 的规范上限，不是真实内存）。
    ///    v2.0 里写 8 / 6 是错的 —— 改成真值反而会让"看起来更假"。
    ///  - hardwareConcurrency = 性能核 + 能效核总数（A15 起为 6，A12/A13 为 6/4）。
    ///  - screen 用 CSS 点的逻辑分辨率（不是物理像素）。
    static let all: [DevicePreset] = [
        DevicePreset(
            id: "iphone16pro", name: "iPhone 16 Pro · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 402, screenHeight: 874, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 62, osVersion: "18.6"),
        DevicePreset(
            id: "iphone16promax", name: "iPhone 16 Pro Max · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 440, screenHeight: 956, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 62, osVersion: "18.6"),
        DevicePreset(
            id: "iphone16", name: "iPhone 16 · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 393, screenHeight: 852, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 62, osVersion: "18.6"),
        DevicePreset(
            id: "iphone15plus", name: "iPhone 15 Plus · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 430, screenHeight: 932, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 62, osVersion: "18.6"),
        DevicePreset(
            id: "iphone15", name: "iPhone 15 · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 393, screenHeight: 852, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 62, osVersion: "18.6"),
        DevicePreset(
            id: "iphone14promax", name: "iPhone 14 Pro Max · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 430, screenHeight: 932, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 62, osVersion: "18.6"),
        DevicePreset(
            id: "iphone14", name: "iPhone 14 · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 390, screenHeight: 844, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 59, osVersion: "18.6"),
        DevicePreset(
            id: "iphone13", name: "iPhone 13 · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 390, screenHeight: 844, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 59, osVersion: "18.6"),
        DevicePreset(
            id: "iphone12", name: "iPhone 12 · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 390, screenHeight: 844, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 59, osVersion: "18.6"),
        DevicePreset(
            id: "iphoneSE", name: "iPhone SE 3 · Safari 18",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 375, screenHeight: 667, devicePixelRatio: 2.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 20, osVersion: "18.6"),
        DevicePreset(
            id: "ipadAir", name: "iPad Air 5 · Safari 18",
            userAgent: "Mozilla/5.0 (iPad; CPU OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 820, screenHeight: 1180, devicePixelRatio: 2.0,
            hardwareConcurrency: 8, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 44, osVersion: "18.6"),
        DevicePreset(
            id: "ipadPro11", name: "iPad Pro 11 · Safari 18",
            userAgent: "Mozilla/5.0 (iPad; CPU OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1",
            screenWidth: 834, screenHeight: 1194, devicePixelRatio: 2.0,
            hardwareConcurrency: 8, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU",
            availInset: 44, osVersion: "18.6")
    ]

    /// 所有预设统一 iOS 18.6 / Safari 18.6 UA：UA 的 OS 版本必须与真实 WebKit
    /// 引擎一致，站点会特性探测真实 JS 引擎版本，UA 写 iOS 16 而引擎是 18
    /// 就是破绽。只变机型级参数（屏幕 / 内存）。
    /// Safari 的 UA 自 iOS 13 起不含硬件型号（统一写 iPhone），
    /// 因此机型差异必须落在 screen / DPR / GPU 上，不能指望 UA。
    static func named(_ id: String) -> DevicePreset {
        all.first { $0.id == id } ?? all.first { $0.id == "iphone15" } ?? all[0]
    }

    /// 只返回手机机型（iPad 的 pointer / touch 特征不同，混用会冲突）
    static var phones: [DevicePreset] {
        all.filter { $0.userAgent.contains("iPhone") }
    }

    static func isPad(_ id: String) -> Bool {
        id.hasPrefix("ipad")
    }
}

// MARK: - 环境（Profile）

struct BrowserProfile: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String = "新环境"
    var group: String = "默认"
    var notes: String = ""
    var tags: [String] = []
    var startURL: String = "https://ip.sb"
    var presetID: String = "iphone15"
    var userAgent: String = DevicePreset.named("iphone15").userAgent
    var language: String = "ja-JP"
    var timezoneID: String = "Asia/Tokyo"
    var screenWidth: Int = 393
    var screenHeight: Int = 852
    var devicePixelRatio: Double = 3.0
    var hardwareConcurrency: Int = 6
    var deviceMemory: Int = 6
    var webGLVendor: String = "Apple Inc."
    var webGLRenderer: String = "Apple GPU"
    /// 噪声默认**关闭**。理由：真机同型号的 Canvas / Audio 哈希高度一致，
    /// 逐环境注入不同噪声会造出「100 台同款 iPhone 的 Canvas 全不同」
    /// 这种真实世界不存在的分布 —— 噪声本身变成指纹。
    /// 开启时按**机型**播种，同机型共享同一份扰动。
    var canvasNoise: Bool = false
    var audioNoise: Bool = false
    /// WebRTC 行为："altered" 按 IP 替换 / "disabled" 彻底禁用 / "real" 不处理
    var webrtcMode: String = "altered"
    /// 是否硬化属性描述符（去掉可被探测的覆写痕迹）
    var hardenDescriptors: Bool = true
    /// 兼容旧版导入
    var blockWebRTC: Bool = true
    var proxyType: ProxyType = .none
    var proxyHost: String = ""
    var proxyPort: Int = 0
    var proxyUser: String = ""
    var proxyPass: String = ""
    /// 上次解析到的出口信息（展示用，不作为指纹来源）
    var lastExitIP: String = ""
    var lastExitCountry: String = ""
    var lastExitCity: String = ""
    var createdAt: Date = Date()
    var lastUsedAt: Date? = nil
    var isFavorite: Bool = false
    var archived: Bool = false

    /// 每个环境稳定的指纹种子：同环境永远同一套指纹，跨环境不同
    var seed: Int {
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        var v = 0
        for b in bytes.prefix(4) { v = (v << 8) | Int(b) }
        return abs(v % 2_000_000_000)
    }

    /// 完整 Safari 风格 Accept-Language
    var acceptLanguageHeader: String {
        let lang = language.isEmpty ? "en-US" : language
        let short = String(lang.prefix(2))
        if lang.hasPrefix("en") {
            if lang == "en-US" { return "en-US,en;q=0.9" }
            return "\(lang),en;q=0.9,en-US;q=0.8"
        }
        return "\(lang),\(short);q=0.9,en-US;q=0.8,en;q=0.7"
    }

    var proxySummary: String {
        switch proxyType {
        case .none: return "直连"
        case .http, .socks5:
            return "\(proxyType.rawValue) \(proxyHost):\(proxyPort)"
        }
    }

    var exitSummary: String {
        if lastExitIP.isEmpty { return "" }
        let place = [lastExitCountry, lastExitCity].filter { !$0.isEmpty }.joined(separator: " · ")
        return place.isEmpty ? lastExitIP : "\(lastExitIP) · \(place)"
    }

    mutating func applyPreset(_ preset: DevicePreset) {
        presetID = preset.id
        userAgent = preset.userAgent
        screenWidth = preset.screenWidth
        screenHeight = preset.screenHeight
        devicePixelRatio = preset.devicePixelRatio
        hardwareConcurrency = preset.hardwareConcurrency
        deviceMemory = preset.deviceMemory
        webGLVendor = preset.webGLVendor
        webGLRenderer = preset.webGLRenderer
    }

    // MARK: - Octo 式「新设备」生成

    /// 生成一套**自洽**的新设备身份。
    ///
    /// 对标 Octo 的做法：不是「逐项随机」，而是**先选一个真实机型，
    /// 再从该机型的真实参数集合里取一个组合**，保证：
    ///   - 屏幕尺寸 / DPR / 核心数 / 内存 / GPU 互相匹配
    ///   - 语言与时区成对出现（不发散成「日语 + 纽约时区」这种组合）
    ///   - 与已有环境不撞车（型号 + 语言 组合唯一）
    ///
    /// - Parameters:
    ///   - existing: 现有环境，用于避重
    ///   - language: 指定语言，传 nil 则按地区随机
    mutating func regenerateAsNewDevice(existing: [BrowserProfile] = [], language forcedLang: String? = nil) {
        // 1. 收集已被占用的「机型 + 语言」组合
        let used = Set(existing.filter { $0.id != self.id }.map { "\($0.presetID)|\($0.language)" })

        // 2. 地区与语言/时区成对表（真实用户几乎不会错配）
        let regions: [(lang: String, tz: String)] = [
            ("ja-JP", "Asia/Tokyo"),
            ("en-US", "America/New_York"),
            ("en-US", "America/Los_Angeles"),
            ("en-GB", "Europe/London"),
            ("zh-CN", "Asia/Shanghai"),
            ("zh-TW", "Asia/Taipei"),
            ("ko-KR", "Asia/Seoul"),
            ("de-DE", "Europe/Berlin"),
            ("fr-FR", "Europe/Paris"),
            ("es-MX", "America/Mexico_City")
        ]

        // 3. 候选组合 = 机型 × 地区，排除已占用
        var candidates: [(DevicePreset, (lang: String, tz: String))] = []
        for preset in DevicePreset.phones {
            for region in regions {
                if let forced = forcedLang, region.lang != forced { continue }
                if used.contains("\(preset.id)|\(region.lang)") { continue }
                candidates.append((preset, region))
            }
        }
        // 全部撞车时退回全量，保证总能生成
        if candidates.isEmpty {
            for preset in DevicePreset.phones {
                for region in regions where forcedLang == nil || region.lang == forcedLang {
                    candidates.append((preset, region))
                }
            }
        }

        // 4. 用 id 派生索引，保证「同 UUID 必得同一组合」但跨环境不同
        let idx = seed % max(candidates.count, 1)
        let (preset, region) = candidates[idx]

        applyPreset(preset)
        language = region.lang
        timezoneID = region.tz
        // GPU 按机型族微调：A16 及以下与 A17/A18 的真实 renderer 字符串一致（都是 Apple GPU），
        // 不做假差异化 —— 假差异化反而制造指纹。
        webGLVendor = "Apple Inc."
        webGLRenderer = "Apple GPU"
        canvasNoise = false
        audioNoise = false
        webrtcMode = "altered"
        hardenDescriptors = true
    }

    /// 自洽性检查：返回发现的问题列表（空 = 通过）
    var consistencyIssues: [String] {
        var issues: [String] = []
        let preset = DevicePreset.named(presetID)

        if screenWidth != preset.screenWidth || screenHeight != preset.screenHeight {
            issues.append("屏幕 \(screenWidth)×\(screenHeight) 与机型 \(preset.name) 不符（应为 \(preset.screenWidth)×\(preset.screenHeight)）")
        }
        if abs(devicePixelRatio - preset.devicePixelRatio) > 0.01 {
            issues.append("DPR \(devicePixelRatio) 与机型不符（应为 \(preset.devicePixelRatio)）")
        }
        if hardwareConcurrency != preset.hardwareConcurrency {
            issues.append("CPU 核心数 \(hardwareConcurrency) 与机型不符（iOS 真机应为 \(preset.hardwareConcurrency)）")
        }
        // iOS WebKit 的 deviceMemory 恒为 4，写别的就是自造破绽
        if deviceMemory != 4 {
            issues.append("deviceMemory=\(deviceMemory) 不真实：iOS WebKit 恒返回 4")
        }
        // 语言与时区必须同区
        if !Self.isPlausibleRegion(language: language, timezone: timezoneID) {
            issues.append("语言 \(language) 与时区 \(timezoneID) 不匹配，风控会直接判定伪造")
        }
        // iPad 与 iPhone 的触摸点数/平台字符串不同
        let isPad = DevicePreset.isPad(presetID)
        if isPad && userAgent.contains("iPhone") {
            issues.append("iPad 机型却使用 iPhone 的 UA")
        }
        if !isPad && userAgent.contains("iPad") {
            issues.append("iPhone 机型却使用 iPad 的 UA")
        }
        return issues
    }

    /// 语言与时区是否属于同一地区（保守白名单）
    static func isPlausibleRegion(language: String, timezone: String) -> Bool {
        guard !language.isEmpty, !timezone.isEmpty else { return false }
        let short = String(language.prefix(2)).lowercased()
        switch short {
        case "ja": return timezone.hasPrefix("Asia/Tokyo")
        case "ko": return timezone.hasPrefix("Asia/Seoul")
        case "zh": return timezone.contains("Shanghai") || timezone.contains("Chongqing")
                        || timezone.contains("Taipei") || timezone.contains("Hong_Kong")
        case "de": return timezone.hasPrefix("Europe/")
        case "fr": return timezone.hasPrefix("Europe/")
        case "en":
            // 英语跨多地区，只要不是明显反向（如英语 + 东京）即可
            return !(timezone.hasPrefix("Asia/Tokyo") || timezone.hasPrefix("Asia/Seoul")
                     || timezone.hasPrefix("Asia/Shanghai"))
        case "es": return timezone.hasPrefix("America/") || timezone.hasPrefix("Europe/Madrid")
        default: return true
        }
    }

    /// 解析一行代理：
    ///   socks5://user:pass@host:port   http://host:port
    ///   host:port   host:port:user:pass
    @discardableResult
    mutating func parseProxyLine(_ raw: String) -> Bool {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        if let range = text.range(of: "://") {
            let scheme = String(text[text.startIndex..<range.lowerBound]).lowercased()
            proxyType = (scheme == "socks5" || scheme == "socks") ? .socks5 : .http
            text = String(text[range.upperBound...])
        }
        if let at = text.lastIndex(of: "@") {
            let cred = String(text[text.startIndex..<at])
            text = String(text[text.index(after: at)...])
            let parts = cred.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                proxyUser = parts[0].removingPercentEncoding ?? parts[0]
                proxyPass = parts[1].removingPercentEncoding ?? parts[1]
            } else if parts.count == 1 {
                proxyUser = parts[0]
            }
        }
        let parts = text.split(separator: ":").map(String.init)
        if parts.count == 2, let port = Int(parts[1]) {
            proxyHost = parts[0]; proxyPort = port
            if proxyType == .none { proxyType = .socks5 }
            return true
        }
        if parts.count == 4, let port = Int(parts[1]) {
            proxyHost = parts[0]; proxyPort = port
            proxyUser = parts[2]; proxyPass = parts[3]
            if proxyType == .none { proxyType = .socks5 }
            return true
        }
        return false
    }
}

// MARK: - 容错解码（旧版 JSON 可平滑导入）

extension BrowserProfile {
    enum CodingKeys: String, CodingKey {
        case id, name, group, notes, tags, startURL, presetID, userAgent, language,
             timezoneID, screenWidth, screenHeight, devicePixelRatio,
             hardwareConcurrency, deviceMemory, webGLVendor, webGLRenderer,
             canvasNoise, audioNoise, webrtcMode, hardenDescriptors, blockWebRTC,
             proxyType, proxyHost, proxyPort, proxyUser, proxyPass,
             lastExitIP, lastExitCountry, lastExitCity,
             createdAt, lastUsedAt, isFavorite, archived
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = BrowserProfile()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? d.id
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? d.name
        group = try c.decodeIfPresent(String.self, forKey: .group) ?? d.group
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? d.notes
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? d.tags
        startURL = try c.decodeIfPresent(String.self, forKey: .startURL) ?? d.startURL
        presetID = try c.decodeIfPresent(String.self, forKey: .presetID) ?? d.presetID
        userAgent = try c.decodeIfPresent(String.self, forKey: .userAgent) ?? d.userAgent
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? d.language
        timezoneID = try c.decodeIfPresent(String.self, forKey: .timezoneID) ?? d.timezoneID
        screenWidth = try c.decodeIfPresent(Int.self, forKey: .screenWidth) ?? d.screenWidth
        screenHeight = try c.decodeIfPresent(Int.self, forKey: .screenHeight) ?? d.screenHeight
        devicePixelRatio = try c.decodeIfPresent(Double.self, forKey: .devicePixelRatio) ?? d.devicePixelRatio
        hardwareConcurrency = try c.decodeIfPresent(Int.self, forKey: .hardwareConcurrency) ?? d.hardwareConcurrency
        deviceMemory = try c.decodeIfPresent(Int.self, forKey: .deviceMemory) ?? d.deviceMemory
        webGLVendor = try c.decodeIfPresent(String.self, forKey: .webGLVendor) ?? d.webGLVendor
        webGLRenderer = try c.decodeIfPresent(String.self, forKey: .webGLRenderer) ?? d.webGLRenderer
        canvasNoise = try c.decodeIfPresent(Bool.self, forKey: .canvasNoise) ?? d.canvasNoise
        audioNoise = try c.decodeIfPresent(Bool.self, forKey: .audioNoise) ?? d.audioNoise
        hardenDescriptors = try c.decodeIfPresent(Bool.self, forKey: .hardenDescriptors) ?? d.hardenDescriptors
        blockWebRTC = try c.decodeIfPresent(Bool.self, forKey: .blockWebRTC) ?? d.blockWebRTC
        if let mode = try c.decodeIfPresent(String.self, forKey: .webrtcMode) {
            webrtcMode = mode
        } else if c.contains(.blockWebRTC) {
            webrtcMode = blockWebRTC ? "disabled" : "real"
        } else {
            webrtcMode = d.webrtcMode
        }
        proxyType = try c.decodeIfPresent(ProxyType.self, forKey: .proxyType) ?? d.proxyType
        proxyHost = try c.decodeIfPresent(String.self, forKey: .proxyHost) ?? d.proxyHost
        proxyPort = try c.decodeIfPresent(Int.self, forKey: .proxyPort) ?? d.proxyPort
        proxyUser = try c.decodeIfPresent(String.self, forKey: .proxyUser) ?? d.proxyUser
        proxyPass = try c.decodeIfPresent(String.self, forKey: .proxyPass) ?? d.proxyPass
        lastExitIP = try c.decodeIfPresent(String.self, forKey: .lastExitIP) ?? d.lastExitIP
        lastExitCountry = try c.decodeIfPresent(String.self, forKey: .lastExitCountry) ?? d.lastExitCountry
        lastExitCity = try c.decodeIfPresent(String.self, forKey: .lastExitCity) ?? d.lastExitCity
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? d.createdAt
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt) ?? nil
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? d.isFavorite
        archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? d.archived
    }
}

// MARK: - Octo 兼容导入模型

/// Octo Browser 导出的 profile 大致形状（字段名按其 API 约定的常见形态），
/// 这里做宽松解析，能对上的就对上，对不上就落默认值。
struct OctoProfileDTO: Decodable {
    var uuid: String?
    var title: String?
    var notes: String?
    var user_agent: String?
    var platform: String?
    var screen_width: Int?
    var screen_height: Int?
    var hardware_concurrency: Int?
    var device_memory: Int?
    var timezone: String?
    var locale: String?
    var proxy: OctoProxyDTO?
    var tags: [String]?

    struct OctoProxyDTO: Decodable {
        var type: String?
        var host: String?
        var port: Int?
        var username: String?
        var password: String?
    }

    func toProfile() -> BrowserProfile {
        var p = BrowserProfile()
        p.name = title ?? "Octo 导入"
        p.notes = notes ?? ""
        p.tags = tags ?? []
        if let ua = user_agent, !ua.isEmpty { p.userAgent = ua }
        if let w = screen_width { p.screenWidth = w }
        if let h = screen_height { p.screenHeight = h }
        if let hc = hardware_concurrency { p.hardwareConcurrency = hc }
        if let dm = device_memory { p.deviceMemory = dm }
        if let tz = timezone, !tz.isEmpty { p.timezoneID = tz }
        if let lc = locale, !lc.isEmpty { p.language = lc }
        if let px = proxy {
            switch (px.type ?? "").lowercased() {
            case "socks5", "socks": p.proxyType = .socks5
            case "http", "https": p.proxyType = .http
            default: p.proxyType = .none
            }
            p.proxyHost = px.host ?? ""
            p.proxyPort = px.port ?? 0
            p.proxyUser = px.username ?? ""
            p.proxyPass = px.password ?? ""
        }
        return p
    }
}
