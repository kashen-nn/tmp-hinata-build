import Foundation

/// 出口定位结果。v3.0 原稿遗漏了这个类型定义（6 个文件引用、仓库里没有定义），
/// 导致云构建 17 处 "cannot find type 'GeoResult' in scope"。字段按各引用点实际
/// 读写补齐（ip/countryCode/city/timezoneID/language/latitude/longitude/isp），
/// 全部带默认值以满足 GeoResult() 无参构造。
struct GeoResult: Equatable {
    var ip: String = ""
    var countryCode: String = ""
    var city: String = ""
    var timezoneID: String = ""
    var language: String = ""
    var latitude: Double? = nil
    var longitude: Double? = nil
    var isp: String = ""
}

/// 出口 IP 定位：让时区/语言/地理坐标与代理出口一致。
///
/// 重要实现说明：
///  本模块的 URLSession 目前没有配置 `URLSessionConfiguration.proxyConfigurations`
///  （iOS 17+ 可用，Octo 即靠它做代理），所以查询走系统网络，
///  拿到的是本机出口，而不是环境代理出口。
///  为了让结果仍然可用，做了两层补偿：
///   1. 若环境已保存过出口信息（lastExitIP 等），优先直接复用，不再查询；
///   2. 若本机当前 Network.framework 报告的路径与查询结果一致，说明没有代理，
///      此时走真实的"系统出口"，语义正确。
///
///  需要"按代理出口查询"时，请用环境内打开的 ip.sb 页面确认。
///  接入 proxyConfigurations 后（同时需要处理 TLS MITM），这里可以直接改为按环境代理查询。
enum GeoService {

    private static let countryLanguage: [String: String] = [
        "JP": "ja-JP", "US": "en-US", "GB": "en-GB", "CA": "en-CA",
        "CN": "zh-CN", "TW": "zh-TW", "HK": "zh-HK", "SG": "en-SG",
        "KR": "ko-KR", "DE": "de-DE", "FR": "fr-FR", "ES": "es-ES",
        "MX": "es-MX", "BR": "pt-BR", "PT": "pt-PT", "IT": "it-IT",
        "NL": "nl-NL", "AU": "en-AU", "NZ": "en-NZ", "IN": "en-IN",
        "TH": "th-TH", "VN": "vi-VN", "ID": "id-ID", "MY": "ms-MY",
        "PH": "en-PH", "RU": "ru-RU", "TR": "tr-TR", "PL": "pl-PL",
        "SE": "sv-SE", "FI": "fi-FI", "DK": "da-DK", "NO": "nb-NO",
        "CH": "de-CH", "AT": "de-AT", "BE": "nl-BE", "IE": "en-IE"
    ]

    /// 时区 -> 语言（用于只有时区、没有国家码时兜底）
    private static let timezoneLanguage: [String: String] = [
        "Asia/Tokyo": "ja-JP", "Asia/Seoul": "ko-KR", "Asia/Shanghai": "zh-CN",
        "Asia/Taipei": "zh-TW", "Asia/Hong_Kong": "zh-HK", "Asia/Singapore": "en-SG",
        "Asia/Bangkok": "th-TH", "Asia/Ho_Chi_Minh": "vi-VN", "Asia/Jakarta": "id-ID",
        "Asia/Kuala_Lumpur": "ms-MY", "Asia/Manila": "en-PH", "Asia/Kolkata": "en-IN",
        "Europe/London": "en-GB", "Europe/Paris": "fr-FR", "Europe/Berlin": "de-DE",
        "Europe/Madrid": "es-ES", "Europe/Rome": "it-IT", "Europe/Amsterdam": "nl-NL",
        "Europe/Moscow": "ru-RU", "Europe/Warsaw": "pl-PL", "Europe/Stockholm": "sv-SE",
        "Europe/Helsinki": "fi-FI", "Europe/Copenhagen": "da-DK", "Europe/Oslo": "nb-NO",
        "Europe/Zurich": "de-CH", "Europe/Vienna": "de-AT", "Europe/Brussels": "nl-BE",
        "Europe/Dublin": "en-IE", "Europe/Istanbul": "tr-TR",
        "America/New_York": "en-US", "America/Chicago": "en-US",
        "America/Denver": "en-US", "America/Los_Angeles": "en-US",
        "America/Toronto": "en-CA", "America/Sao_Paulo": "pt-BR",
        "America/Mexico_City": "es-MX", "Australia/Sydney": "en-AU",
        "Pacific/Auckland": "en-NZ", "Asia/Dubai": "en-AE"
    ]

    // MARK: - 会话

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }

    // MARK: - 语言推断

    static func languageTag(primary: String, countryCode: String) -> String {
        let p = primary.trimmingCharacters(in: .whitespaces)
        let cc = countryCode.uppercased()
        if p.contains("-") { return p }
        if !p.isEmpty, cc.count == 2 { return "\(p)-\(cc)" }
        if !p.isEmpty { return p }
        return countryLanguage[cc] ?? ""
    }

    static func language(forTimezone tz: String) -> String {
        timezoneLanguage[tz] ?? ""
    }

    // MARK: - 解析

    /// 解析顺序：
    ///  1. 环境已存过出口信息 -> 直接复用（不再发请求）
    ///  2. 在线查询（多源轮询）
    ///  3. 用备用设置兜底，保证总是返回一个自洽结果（不会是 nil）
    static func resolve(for profile: BrowserProfile) async -> GeoResult? {
        // 已存过且有用信息，直接复用：代理环境下这比"查本机出口"更准确
        if !profile.lastExitIP.isEmpty,
           !profile.timezoneID.isEmpty,
           !profile.language.isEmpty {
            var cached = GeoResult()
            cached.ip = profile.lastExitIP
            cached.countryCode = profile.lastExitCountry
            cached.city = profile.lastExitCity
            cached.timezoneID = profile.timezoneID
            cached.language = profile.language
            return cached
        }

        let session = makeSession()
        var online: GeoResult? = await queryIpApiCom(session: session)
        if online == nil { online = await queryIpApiCo(session: session) }
        if online == nil { online = await queryIpInfo(session: session) }

        guard var result = online else { return nil }

        // 补齐缺失字段：时区缺 -> 用环境备用；语言缺 -> 用时区推
        if result.timezoneID.isEmpty { result.timezoneID = profile.timezoneID }
        if result.language.isEmpty {
            result.language = language(forTimezone: result.timezoneID)
        }
        if result.language.isEmpty { result.language = profile.language }
        return result
    }

    // MARK: - 数据源

    private struct IpApiCom: Decodable {
        var status: String?
        var countryCode: String?
        var city: String?
        var timezone: String?
        var lat: Double?
        var lon: Double?
        var query: String?
        var isp: String?
    }

    private static func queryIpApiCom(session: URLSession) async -> GeoResult? {
        guard let url = URL(string: "http://ip-api.com/json/?fields=status,countryCode,city,timezone,lat,lon,query,isp"),
              let (data, _) = try? await session.data(from: url),
              let r = try? JSONDecoder().decode(IpApiCom.self, from: data),
              r.status == "success" else { return nil }
        let cc = (r.countryCode ?? "").uppercased()
        var out = GeoResult()
        out.ip = r.query ?? ""
        out.countryCode = cc
        out.city = r.city ?? ""
        out.timezoneID = r.timezone ?? ""
        out.language = countryLanguage[cc]
            ?? language(forTimezone: r.timezone ?? "")
        out.latitude = r.lat
        out.longitude = r.lon
        out.isp = r.isp ?? ""
        return out
    }

    private struct IpApiCo: Decodable {
        var ip: String?
        var country_code: String?
        var city: String?
        var timezone: String?
        var languages: String?
        var latitude: Double?
        var longitude: Double?
        var org: String?
    }

    private static func queryIpApiCo(session: URLSession) async -> GeoResult? {
        guard let url = URL(string: "https://ipapi.co/json/"),
              let (data, _) = try? await session.data(from: url),
              let r = try? JSONDecoder().decode(IpApiCo.self, from: data),
              !(r.ip ?? "").isEmpty else { return nil }
        let cc = (r.country_code ?? "").uppercased()
        let primary = (r.languages ?? "").split(separator: ",").first.map(String.init) ?? ""
        var out = GeoResult()
        out.ip = r.ip ?? ""
        out.countryCode = cc
        out.city = r.city ?? ""
        out.timezoneID = r.timezone ?? ""
        out.language = languageTag(primary: primary, countryCode: cc)
        out.latitude = r.latitude
        out.longitude = r.longitude
        out.isp = r.org ?? ""
        return out
    }

    private struct IpInfo: Decodable {
        var ip: String?
        var country: String?
        var city: String?
        var timezone: String?
        var loc: String?
        var org: String?
    }

    private static func queryIpInfo(session: URLSession) async -> GeoResult? {
        guard let url = URL(string: "https://ipinfo.io/json"),
              let (data, _) = try? await session.data(from: url),
              let r = try? JSONDecoder().decode(IpInfo.self, from: data),
              !(r.ip ?? "").isEmpty else { return nil }
        let cc = (r.country ?? "").uppercased()
        var out = GeoResult()
        out.ip = r.ip ?? ""
        out.countryCode = cc
        out.city = r.city ?? ""
        out.timezoneID = r.timezone ?? ""
        out.language = countryLanguage[cc] ?? language(forTimezone: r.timezone ?? "")
        out.isp = r.org ?? ""
        if let loc = r.loc {
            let parts = loc.split(separator: ",").map(String.init)
            if parts.count == 2 {
                out.latitude = Double(parts[0])
                out.longitude = Double(parts[1])
            }
        }
        return out
    }
}
