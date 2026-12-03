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
    let platform: String
    let screenWidth: Int
    let screenHeight: Int
    let devicePixelRatio: Double
    let hardwareConcurrency: Int
    let deviceMemory: Int
    let webGLVendor: String
    let webGLRenderer: String

    static let all: [DevicePreset] = [
        DevicePreset(
            id: "iphone16pro", name: "iPhone 16 Pro · Safari 27",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 27_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1",
            platform: "iPhone",
            screenWidth: 402, screenHeight: 874, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 8,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU"),
        DevicePreset(
            id: "iphone16", name: "iPhone 16 · Safari 27",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 27_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1",
            platform: "iPhone",
            screenWidth: 393, screenHeight: 852, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 8,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU"),
        DevicePreset(
            id: "iphone15", name: "iPhone 15 · Safari 27",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 27_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1",
            platform: "iPhone",
            screenWidth: 393, screenHeight: 852, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 6,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU"),
        DevicePreset(
            id: "iphone15plus", name: "iPhone 15 Plus · Safari 27",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 27_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1",
            platform: "iPhone",
            screenWidth: 430, screenHeight: 932, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 6,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU"),
        DevicePreset(
            id: "iphone14", name: "iPhone 14 · Safari 27",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 27_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1",
            platform: "iPhone",
            screenWidth: 390, screenHeight: 844, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 6,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU"),
        DevicePreset(
            id: "iphone13", name: "iPhone 13 · Safari 27",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 27_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1",
            platform: "iPhone",
            screenWidth: 390, screenHeight: 844, devicePixelRatio: 3.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU"),
        DevicePreset(
            id: "iphoneSE", name: "iPhone SE 3 · Safari 27",
            userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 27_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1",
            platform: "iPhone",
            screenWidth: 375, screenHeight: 667, devicePixelRatio: 2.0,
            hardwareConcurrency: 6, deviceMemory: 4,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU"),
        DevicePreset(
            id: "ipadAir", name: "iPad Air 5 · Safari 27",
            userAgent: "Mozilla/5.0 (iPad; CPU OS 27_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1",
            platform: "iPad",
            screenWidth: 820, screenHeight: 1180, devicePixelRatio: 2.0,
            hardwareConcurrency: 8, deviceMemory: 8,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU"),
        DevicePreset(
            id: "ipadPro", name: "iPad Pro 11 · Safari 27",
            userAgent: "Mozilla/5.0 (iPad; CPU OS 27_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.2 Mobile/15E148 Safari/604.1",
            platform: "iPad",
            screenWidth: 834, screenHeight: 1194, devicePixelRatio: 2.0,
            hardwareConcurrency: 8, deviceMemory: 8,
            webGLVendor: "Apple Inc.", webGLRenderer: "Apple GPU")
    ]

    /// 所有预设的 UA 与机主真机对齐（iPhone 15 Pro，iOS 27.2）：UA 的 OS
    /// 版本必须与真实 WebKit 引擎一致，站点会特性探测真实 JS 引擎版本，
    /// 对不上就是破绽。只变机型级参数（屏幕 / 核数）。真机升级系统后，
    /// 这里的 UA 版本要跟着升。
    /// deviceMemory 按 AdsPower 的做法注入（配置驱动，Navigator.prototype）：
    /// Mitchell 2026-12-01 指示与 AdsPower 一模一样，覆盖此前"不注入"的判断。
    static func named(_ id: String) -> DevicePreset {
        all.first { $0.id == id } ?? all[2]
    }

    /// iOS 小版本变体（真实设备在野分布）：引擎始终是真机 27.2 WebKit，
    /// 27.0/27.1 是同一大版本差一个小版本，AdsPower 同样按环境轮换 UA 版本。
    /// 加权让多数环境落在与真机完全一致的 27.2。
    static let osVariants: [(os: String, version: String)] = [
        ("27_2", "27.2"), ("27_2", "27.2"), ("27_1", "27.1"), ("27_0", "27.0")
    ]

    /// 每个环境一份自己的 UA：由环境种子选小版本，环境内稳定、跨环境不同。
    func variantUserAgent(seed: Int) -> String {
        let v = DevicePreset.osVariants[abs(seed) % DevicePreset.osVariants.count]
        return userAgent
            .replacingOccurrences(of: "OS 27_2", with: "OS \(v.os)")
            .replacingOccurrences(of: "Version/27.2", with: "Version/\(v.version)")
    }

    /// 判断某个 UA 是否是预设自带的标准 UA（任意已发布版本，含旧版
    /// iOS 18 那套）。用户手改过的 UA 返回 nil，永不被覆盖。
    static func stockPreset(forUserAgent ua: String) -> DevicePreset? {
        var s = ua
        for v in ["18_0", "27_0", "27_1", "27_2"] {
            s = s.replacingOccurrences(of: "OS \(v)", with: "OS 27_2")
        }
        for v in ["18.0", "27.0", "27.1", "27.2"] {
            s = s.replacingOccurrences(of: "Version/\(v)", with: "Version/27.2")
        }
        return all.first { $0.userAgent == s }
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
    var platform: String = "iPhone"
    var language: String = "ja-JP"
    /// 手动语言列表（照 AdsPower MobileConfigDTO 的 languages 来源枚举：
    /// 有值 = manual([String])，nil/空 = ip 跟随出口）。Optional 存储属性
    /// 保证旧环境 JSON 缺这两个键时仍可解码。
    var languagesManual: [String]? = nil
    /// 地区（AdsPower MobileConfigDTO 的 locale 字段），如 ja-JP；nil = 用 language。
    var locale: String? = nil
    var timezoneID: String = "Asia/Tokyo"
    /// 语言/时区来源模式（AdsPower ProfileDTO 的 localeMode/timezoneMode）：
    /// 默认 detected = 跟随出口 IP 检测值（AdsPower 的规则）；在编辑器里
    /// 关掉开关即切回 manual（以这里设的为准）。
    var langAuto: Bool = true
    var tzAuto: Bool = true
    /// 请勿跟踪（AdsPower 启动配置的 doNotTrack）：开 = 请求带 DNT: 1
    /// 头且 navigator.doNotTrack = "1"。
    var doNotTrack: Bool = false
    /// 摄像头视频源（AdsPower 的 cameraVideoSource）：填视频 URL 后
    /// getUserMedia 的视频轨用该视频的 captureStream 代替真实摄像头。
    var cameraVideoURL: String? = nil
    /// 环境 Cookies（AdsPower ProfileDTO/ProfileOpenDetail 的 cookies）：
    /// JSON 数组格式 [{name, value, domain, path, expires, secure,
    /// httpOnly}]，打开环境时注入该环境的数据存储；空 = 不注入。
    var cookiesText: String = ""
    /// 媒体设备伪装开关（AdsPower fingerprintSettings.mediaDevices）：
    /// 关 = enumerateDevices 返回真机设备 ID，不做种子别名替换。
    var mediaDevicesSpoof: Bool = true
    /// 地理定位模式（AdsPower ProfileDTO 的 geolocationMode）：
    /// "follow" 跟随出口 IP 定位（手动坐标优先）/ "manual" 只用手动
    /// 坐标 / "off" 关闭（网站请求定位一律拒绝）。
    var geoMode: String = "follow"
    /// 首次打开时额外打开的标签页网址（AdsPower ProfileOpenDetail
    /// 的 openfbTabs）：已有保存标签时不生效（那边走标签恢复）。
    var extraStartURLs: [String] = []
    /// 手动地理坐标（AdsPower ProfileDTO 的 manualLatitude/manualLongitude）：
    /// 两项都填才生效，优先于出口 IP 定位；都空 = 用定位结果。
    var geoLatitude: Double? = nil
    var geoLongitude: Double? = nil
    var screenWidth: Int = 393
    var screenHeight: Int = 852
    var devicePixelRatio: Double = 3.0
    var hardwareConcurrency: Int = 6
    var deviceMemory: Int = 6
    var webGLVendor: String = "Apple Inc."
    var webGLRenderer: String = "Apple GPU"
    var canvasNoise: Bool = true
    var audioNoise: Bool = true
    /// 分项稳定噪声 ID（AdsPower 的 canvasID/audioID/clientRectsID/
    /// webglImageID）：各指纹项独立种子，0 = 按环境 ID 稳定派生。
    var canvasNoiseID: Int = 0
    var audioNoiseID: Int = 0
    var rectsNoiseID: Int = 0
    var webglNoiseID: Int = 0
    /// 语音伪装开关（AdsPower 的 speechSwitch），关 = 不轮转语音列表。
    var speechEnabled: Bool = true
    /// 自动分辨率（AdsPower 的 automaticScreenResolution）：开 = 用真机
    /// 屏幕尺寸，不伪装 Screen/DPR。
    var screenAuto: Bool = false
    /// WebGL 伪装开关：关 = vendor/renderer 返回真机原生值。
    var webGLSpoof: Bool = true
    /// 最近一次出口检测到的值（AdsPower 的 detectedLocale/timezone/
    /// country/region/city）：仅展示与对照，永不作为生效值。
    var lastDetectedLanguage: String? = nil
    var lastDetectedTimezone: String? = nil
    var lastDetectedCountry: String? = nil
    var lastDetectedRegion: String? = nil
    var lastDetectedCity: String? = nil
    /// 出口检测坐标（AdsPower 的 detectedLatitude/detectedLongitude）：
    /// 仅展示，与 lastDetected* 一样永不直接作为生效值（生效坐标走
    /// 会话的 geo 解析，手动坐标优先）。
    var lastDetectedLatitude: Double? = nil
    var lastDetectedLongitude: Double? = nil
    /// WebRTC 行为："altered" 按 IP 替换 / "disabled" 彻底禁用 / "real" 不处理
    var webrtcMode: String = "altered"
    /// 是否硬化属性描述符（去掉可被探测的覆写痕迹）
    var hardenDescriptors: Bool = true
    /// 每次打开环境自动换一套指纹：会话级随机种子驱动 UA 版本变体、
    /// WebRTC 本地 IP、Canvas/音频噪声；存档里的指纹本身不改，
    /// 关掉开关即回到同一环境永远同一套的固定模式
    var autoRotateFingerprint: Bool = true
    /// 本次会话的临时种子（不进 CodingKeys，永不持久化）
    var sessionSeed: Int? = nil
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
        if let sessionSeed { return sessionSeed }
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
        userAgent = preset.variantUserAgent(seed: seed)
        platform = preset.platform
        screenWidth = preset.screenWidth
        screenHeight = preset.screenHeight
        devicePixelRatio = preset.devicePixelRatio
        hardwareConcurrency = preset.hardwareConcurrency
        deviceMemory = preset.deviceMemory
        webGLVendor = preset.webGLVendor
        webGLRenderer = preset.webGLRenderer
    }

    /// 自洽性检查（移植自 v3.0）：返回发现的问题列表（空 = 通过）。
    /// 与 v3.0 的一处差异：deviceMemory 不写死为 4，而是与预设值比对
    /// ——合并版按 AdsPower 的配置驱动取值（各机型 8/6/4），写死 4 会误报。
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
            issues.append("CPU 核心数 \(hardwareConcurrency) 与机型不符（应为 \(preset.hardwareConcurrency)）")
        }
        if deviceMemory != preset.deviceMemory {
            issues.append("deviceMemory \(deviceMemory) 与机型不符（应为 \(preset.deviceMemory)）")
        }
        if !Self.isPlausibleRegion(language: language, timezone: timezoneID) {
            issues.append("语言 \(language) 与时区 \(timezoneID) 不匹配，风控会直接判定伪造")
        }
        let isPad = preset.platform == "iPad"
        if isPad && userAgent.contains("iPhone") {
            issues.append("iPad 机型却使用 iPhone 的 UA")
        }
        if !isPad && userAgent.contains("iPad") {
            issues.append("iPhone 机型却使用 iPad 的 UA")
        }
        return issues
    }

    /// 语言与时区是否属于同一地区（保守白名单，移植自 v3.0）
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
        if parts.count >= 4, let port = Int(parts[1]) {
            proxyHost = parts[0]; proxyPort = port
            proxyUser = parts[2]
            proxyPass = parts[3...].joined(separator: ":")   // 密码里可以带冒号
            if proxyType == .none { proxyType = .socks5 }
            return true
        }
        return false
    }
}

// MARK: - 容错解码（旧版 JSON 可平滑导入）

extension BrowserProfile {
    enum CodingKeys: String, CodingKey {
        case id, name, group, notes, tags, startURL, presetID, userAgent, platform, language,
             languagesManual, locale, geoLatitude, geoLongitude, langAuto, tzAuto, doNotTrack, cameraVideoURL,
             cookiesText, mediaDevicesSpoof, geoMode, extraStartURLs,
             canvasNoiseID, audioNoiseID, rectsNoiseID, webglNoiseID, speechEnabled, screenAuto, webGLSpoof,
             lastDetectedLanguage, lastDetectedTimezone, lastDetectedCountry, lastDetectedRegion, lastDetectedCity,
             lastDetectedLatitude, lastDetectedLongitude,
             timezoneID, screenWidth, screenHeight, devicePixelRatio,
             hardwareConcurrency, deviceMemory, webGLVendor, webGLRenderer,
             canvasNoise, audioNoise, webrtcMode, hardenDescriptors, autoRotateFingerprint, blockWebRTC,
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
        platform = try c.decodeIfPresent(String.self, forKey: .platform) ?? d.platform
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? d.language
        languagesManual = try c.decodeIfPresent([String].self, forKey: .languagesManual) ?? nil
        geoLatitude = try c.decodeIfPresent(Double.self, forKey: .geoLatitude) ?? nil
        geoLongitude = try c.decodeIfPresent(Double.self, forKey: .geoLongitude) ?? nil
        locale = try c.decodeIfPresent(String.self, forKey: .locale) ?? nil
        timezoneID = try c.decodeIfPresent(String.self, forKey: .timezoneID) ?? d.timezoneID
        langAuto = try c.decodeIfPresent(Bool.self, forKey: .langAuto) ?? d.langAuto
        tzAuto = try c.decodeIfPresent(Bool.self, forKey: .tzAuto) ?? d.tzAuto
        doNotTrack = try c.decodeIfPresent(Bool.self, forKey: .doNotTrack) ?? d.doNotTrack
        cameraVideoURL = try c.decodeIfPresent(String.self, forKey: .cameraVideoURL) ?? nil
        cookiesText = try c.decodeIfPresent(String.self, forKey: .cookiesText) ?? d.cookiesText
        mediaDevicesSpoof = try c.decodeIfPresent(Bool.self, forKey: .mediaDevicesSpoof) ?? d.mediaDevicesSpoof
        geoMode = try c.decodeIfPresent(String.self, forKey: .geoMode) ?? d.geoMode
        extraStartURLs = try c.decodeIfPresent([String].self, forKey: .extraStartURLs) ?? d.extraStartURLs
        canvasNoiseID = try c.decodeIfPresent(Int.self, forKey: .canvasNoiseID) ?? d.canvasNoiseID
        audioNoiseID = try c.decodeIfPresent(Int.self, forKey: .audioNoiseID) ?? d.audioNoiseID
        rectsNoiseID = try c.decodeIfPresent(Int.self, forKey: .rectsNoiseID) ?? d.rectsNoiseID
        webglNoiseID = try c.decodeIfPresent(Int.self, forKey: .webglNoiseID) ?? d.webglNoiseID
        speechEnabled = try c.decodeIfPresent(Bool.self, forKey: .speechEnabled) ?? d.speechEnabled
        screenAuto = try c.decodeIfPresent(Bool.self, forKey: .screenAuto) ?? d.screenAuto
        webGLSpoof = try c.decodeIfPresent(Bool.self, forKey: .webGLSpoof) ?? d.webGLSpoof
        lastDetectedLanguage = try c.decodeIfPresent(String.self, forKey: .lastDetectedLanguage) ?? nil
        lastDetectedTimezone = try c.decodeIfPresent(String.self, forKey: .lastDetectedTimezone) ?? nil
        lastDetectedCountry = try c.decodeIfPresent(String.self, forKey: .lastDetectedCountry) ?? nil
        lastDetectedRegion = try c.decodeIfPresent(String.self, forKey: .lastDetectedRegion) ?? nil
        lastDetectedCity = try c.decodeIfPresent(String.self, forKey: .lastDetectedCity) ?? nil
        lastDetectedLatitude = try c.decodeIfPresent(Double.self, forKey: .lastDetectedLatitude) ?? nil
        lastDetectedLongitude = try c.decodeIfPresent(Double.self, forKey: .lastDetectedLongitude) ?? nil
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
        autoRotateFingerprint = try c.decodeIfPresent(Bool.self, forKey: .autoRotateFingerprint) ?? d.autoRotateFingerprint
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

/// 稳定派生分项噪声种子：FNV-1a（环境 ID + 项名），跨启动稳定。
func stableNoiseSeed(for id: UUID, tag: String) -> Int {
    var h: UInt64 = 0xcbf29ce484222325
    for b in (id.uuidString + ":" + tag).utf8 {
        h ^= UInt64(b)
        h = h &* 0x100000001b3
    }
    return Int(h % 1_000_000_000) + 1
}

// MARK: - AdsPower 格式导入模型

/// AdsPower 导出的 profile 形状（字段名按其 ProfileDTO：manualLocale /
/// manualTimezone / manualLatitude / manualLongitude / userAgent / proxy），
/// 宽松解析：驼峰与下划线两种拼写都认，对不上就落默认值。
struct AdsPowerProfileDTO: Decodable {
    var name: String?
    var userAgent: String?
    var manualLocale: String?
    var manualTimezone: String?
    var manualLatitude: Double?
    var manualLongitude: Double?
    var proxy: AdsPowerProxyDTO?
    // 以下按 swiftdc 反编译出的 ProfileDTO 全字段补齐（2026-12-03）
    var description: String?
    var tags: [String]?
    var cookies: String?
    var webRTCMode: String?
    var doNotTrack: String?
    var geolocationMode: String?
    var localeMode: String?
    var timezoneMode: String?

    struct AdsPowerProxyDTO: Decodable {
        var type: String?
        var host: String?
        var port: Int?
        var username: String?
        var password: String?
    }

    private enum K: String, CodingKey {
        case name, title, userAgent, user_agent
        case manualLocale, locale, manualTimezone, timezone
        case manualLatitude, manualLongitude, proxy
        case description, remark, tags, cookies, webRTCMode, doNotTrack
        case geolocationMode, localeMode, timezoneMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        name = try c.decodeIfPresent(String.self, forKey: .name)
            ?? c.decodeIfPresent(String.self, forKey: .title)
        userAgent = try c.decodeIfPresent(String.self, forKey: .userAgent)
            ?? c.decodeIfPresent(String.self, forKey: .user_agent)
        manualLocale = try c.decodeIfPresent(String.self, forKey: .manualLocale)
            ?? c.decodeIfPresent(String.self, forKey: .locale)
        manualTimezone = try c.decodeIfPresent(String.self, forKey: .manualTimezone)
            ?? c.decodeIfPresent(String.self, forKey: .timezone)
        manualLatitude = try c.decodeIfPresent(Double.self, forKey: .manualLatitude)
        manualLongitude = try c.decodeIfPresent(Double.self, forKey: .manualLongitude)
        proxy = try c.decodeIfPresent(AdsPowerProxyDTO.self, forKey: .proxy)
        description = try c.decodeIfPresent(String.self, forKey: .description)
            ?? c.decodeIfPresent(String.self, forKey: .remark)
        tags = try c.decodeIfPresent([String].self, forKey: .tags)
        cookies = try c.decodeIfPresent(String.self, forKey: .cookies)
        webRTCMode = try c.decodeIfPresent(String.self, forKey: .webRTCMode)
        doNotTrack = try c.decodeIfPresent(String.self, forKey: .doNotTrack)
        geolocationMode = try c.decodeIfPresent(String.self, forKey: .geolocationMode)
        localeMode = try c.decodeIfPresent(String.self, forKey: .localeMode)
        timezoneMode = try c.decodeIfPresent(String.self, forKey: .timezoneMode)
    }

    func toProfile() -> BrowserProfile {
        var p = BrowserProfile()
        p.name = name ?? "AdsPower 导入"
        if let ua = userAgent, !ua.isEmpty { p.userAgent = ua }
        if let lc = manualLocale, !lc.isEmpty { p.language = lc }
        if let tz = manualTimezone, !tz.isEmpty { p.timezoneID = tz }
        if let la = manualLatitude, let lo = manualLongitude {
            p.geoLatitude = la; p.geoLongitude = lo
        }
        if let d = description, !d.isEmpty { p.notes = d }
        if let t = tags, !t.isEmpty { p.tags = t }
        if let ck = cookies, !ck.isEmpty { p.cookiesText = ck }
        if let wm = webRTCMode, ["altered", "disabled", "real"].contains(wm) {
            p.webrtcMode = wm
        }
        if let dnt = doNotTrack {
            p.doNotTrack = (dnt == "1" || dnt.lowercased() == "true")
        }
        if let gm = geolocationMode, ["follow", "manual", "off"].contains(gm) {
            p.geoMode = gm
        }
        if localeMode == "manual" { p.langAuto = false }
        if timezoneMode == "manual" { p.tzAuto = false }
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

// MARK: - 代理库（AdsPower 的 ProxyListView / AddedProxyPicker 对应物）

/// 一条收藏的代理：存在代理库里，编辑任何环境时一键填入，
/// 不必每个环境重复粘贴。
struct SavedProxy: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String = ""
    var type: ProxyType = .http
    var host: String = ""
    var port: Int = 0
    var user: String = ""
    var pass: String = ""

    var summary: String {
        name.isEmpty ? "\(host):\(port)" : name
    }
}

/// 代理库的本地存储（UserDefaults JSON，量级很小）。
enum ProxyLibrary {
    private static let key = "hinata.proxyLibrary"

    static func load() -> [SavedProxy] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([SavedProxy].self, from: data)
        else { return [] }
        return list
    }

    static func save(_ list: [SavedProxy]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
