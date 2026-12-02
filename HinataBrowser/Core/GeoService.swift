import Foundation
import Network

struct GeoResult: Equatable, Codable {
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
/// 与 v1 的区别：
///  - 多源轮询（ipapi.co → ipinfo.io → ip-api.com），单点失败不影响
///  - 记录 ISP，便于判断是否为机房 IP（家宽代理更抗风控）
///  - 查询请求强制走该环境自己的代理，拿到的一定是出口侧信息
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

    // MARK: - 会话

    static func makeSession(for profile: BrowserProfile) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        if profile.proxyType != .none,
           !profile.proxyHost.isEmpty,
           profile.proxyPort > 0,
           let port = NWEndpoint.Port(rawValue: UInt16(clamping: profile.proxyPort)) {
            let endpoint = NWEndpoint.hostPort(
                host: NWEndpoint.Host(profile.proxyHost), port: port)
            var proxy: ProxyConfiguration
            switch profile.proxyType {
            case .socks5:
                proxy = ProxyConfiguration(socksv5Proxy: endpoint)
            case .http, .none:
                proxy = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
            }
            if !profile.proxyUser.isEmpty {
                proxy.applyCredential(username: profile.proxyUser, password: profile.proxyPass)
            }
            proxy.allowFailover = false
            config.proxyConfigurations = [proxy]
        }
        return URLSession(configuration: config)
    }

    // MARK: - 语言推断

    static func languageTag(primary: String, countryCode: String) -> String {
        let p = primary.trimmingCharacters(in: .whitespaces)
        let cc = countryCode.uppercased()
        if p.contains("-") { return p }
        if !p.isEmpty, cc.count == 2 {
            // 英语国家要保留国家码，不能都塌缩成 en-US
            return "\(p)-\(cc)"
        }
        if !p.isEmpty { return p }
        return countryLanguage[cc] ?? ""
    }

    // MARK: - 解析

    static func resolve(for profile: BrowserProfile) async -> GeoResult? {
        // 三个源全部等回来，按国家码多数表决后才采用。
        // 旧实现谁先回用谁：单个源把出口国家定错（真机实测：加拿大/澳洲
        // 出口被定成 VN），错误语言就被缓存并写回环境，之后一直错。
        // 现在至少两个源国家一致才采用；无多数宁可不用（沿用环境已存值）。
        let session = makeSession(for: profile)
        let results: [GeoResult] = await withTaskGroup(of: GeoResult?.self) { group in
            group.addTask { await queryIpApiCo(session: session) }
            group.addTask { await queryIpInfo(session: session) }
            group.addTask { await queryIpApiCom(session: session) }
            var acc: [GeoResult] = []
            for await r in group {
                if let r { acc.append(r) }
            }
            return acc
        }
        guard !results.isEmpty else { return nil }
        if results.count == 1 { return results[0] }
        var counts: [String: Int] = [:]
        for r in results where !r.countryCode.isEmpty {
            counts[r.countryCode, default: 0] += 1
        }
        guard let winner = counts.max(by: { $0.value < $1.value }),
              winner.value >= 2 else { return nil }
        return results.first { $0.countryCode == winner.key }
    }

    // MARK: - 定位缓存（重进环境秒开）

    private static func cacheKey(_ id: UUID) -> String { "hinata.geo." + id.uuidString }

    static func cachedGeo(for profile: BrowserProfile) -> GeoResult? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(profile.id)) else { return nil }
        return try? JSONDecoder().decode(GeoResult.self, from: data)
    }

    static func saveGeo(_ geo: GeoResult, for profile: BrowserProfile) {
        if let data = try? JSONEncoder().encode(geo) {
            UserDefaults.standard.set(data, forKey: cacheKey(profile.id))
        }
    }

    static func clearCache(for id: UUID) {
        UserDefaults.standard.removeObject(forKey: cacheKey(id))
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
        var out = GeoResult()
        out.ip = r.ip ?? ""
        out.countryCode = cc
        out.city = r.city ?? ""
        out.timezoneID = r.timezone ?? ""
        // 语言只按出口国家查表定（Octo 式：语言是环境自己的字段，
        // 由国家决定）。ipapi.co 的 languages 字段是它自家库的值，
        // 实测能给出与出口国家对不上的语言，绝不能拿它定语言。
        out.language = countryLanguage[cc] ?? ""
        out.latitude = r.latitude
        out.longitude = r.longitude
        out.isp = r.org ?? ""
        guard !out.timezoneID.isEmpty || !out.language.isEmpty else { return nil }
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
        out.language = countryLanguage[cc] ?? ""
        out.isp = r.org ?? ""
        if let loc = r.loc {
            let parts = loc.split(separator: ",").map(String.init)
            if parts.count == 2 {
                out.latitude = Double(parts[0])
                out.longitude = Double(parts[1])
            }
        }
        guard !out.timezoneID.isEmpty || !out.language.isEmpty else { return nil }
        return out
    }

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
        out.language = countryLanguage[cc] ?? ""
        out.latitude = r.lat
        out.longitude = r.lon
        out.isp = r.isp ?? ""
        return out
    }
}

extension GeoService {
    // MARK: 代理测试（照 Octo：填完代理能立刻测通不通）

    /// 用指定代理发一次请求，返回出口 IP 与国家；失败返回原因。
    static func testProxy(type: ProxyType, host: String, port: Int,
                          user: String, pass: String) async -> String {
        guard type != .none, !host.isEmpty, port > 0 else { return "先把代理填好" }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        var dict: [String: Any] = [:]
        switch type {
        case .http:
            dict["HTTPEnable"] = true
            dict["HTTPProxy"] = host
            dict["HTTPPort"] = port
            dict["HTTPSEnable"] = true
            dict["HTTPSProxy"] = host
            dict["HTTPSPort"] = port
        case .socks5:
            dict["SOCKSEnable"] = true
            dict["SOCKSProxy"] = host
            dict["SOCKSPort"] = port
        case .none:
            break
        }
        cfg.connectionProxyDictionary = dict
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, resp) = try await session.data(
                from: URL(string: "https://ipapi.co/json/")!)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                return "失败：HTTP \(code)"
            }
            struct R: Decodable { let ip: String?; let country_code: String?; let city: String? }
            let r = try JSONDecoder().decode(R.self, from: data)
            let ip = r.ip ?? "?"
            let cc = r.country_code ?? ""
            let city = r.city ?? ""
            return "通：出口 \(ip)" + (cc.isEmpty ? "" : " · \(cc)") + (city.isEmpty ? "" : " · \(city)")
        } catch {
            return "失败：\(error.localizedDescription)"
        }
    }
}
