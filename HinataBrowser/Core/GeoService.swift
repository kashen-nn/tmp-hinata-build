import Foundation
import Network

struct GeoResult: Equatable, Codable {
    var ip: String = ""
    var countryCode: String = ""
    var city: String = ""
    var timezoneID: String = ""
    var language: String = ""
    var languages: [String] = []
    var fetchedAt: Date = Date(timeIntervalSince1970: 0)
    var latitude: Double? = nil
    var longitude: Double? = nil
    var isp: String = ""
    var region: String = ""
    var postalCode: String = ""
}

/// 出口 IP 定位：让时区/语言/地理坐标与代理出口一致。
///
/// 与 v1 的区别：
///  - 多源轮询（ipapi.co → ipinfo.io → ip-api.com），单点失败不影响
///  - 记录 ISP，便于判断是否为机房 IP（家宽代理更抗风控）
///  - 查询请求强制走该环境自己的代理，拿到的一定是出口侧信息
enum GeoService {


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

    // MARK: - 解析（照 AdsPower 3.2.0 的 PublicIPResolver 反编译实证）

    /// 单源顺序查询：ipapi.co 主查，失败才回退 ifconfig.co；
    /// 查询走环境自己的代理（makeSession），结果即该环境的出口信息。
    /// 语言用 ipapi 返回的 languages 字段（逗号分隔的国家语言列表）；
    /// ifconfig 没有 languages 字段，回退时语言留空（沿用环境已存值）。
    static func resolve(for profile: BrowserProfile) async -> GeoResult? {
        let session = makeSession(for: profile)
        if let r = await queryIpApiCo(session: session) { return r }
        if let r = await queryIfconfig(session: session) { return r }
        return await queryIpApiCom(session: session)
    }

    private struct IpApiCom: Decodable {
        var query: String?
        var countryCode: String?
        var regionName: String?
        var city: String?
        var timezone: String?
        var lat: Double?
        var lon: Double?
        var isp: String?
        var zip: String?
    }

    /// ip-api.com（AdsPower 的 IP 检测候选之一）：字段齐（含时区/经纬度/
    /// 邮编），但没有 languages——语言留空，调用方沿用已存值。
    private static func queryIpApiCom(session: URLSession) async -> GeoResult? {
        guard let url = URL(string: "http://ip-api.com/json/"),
              let (data, resp) = try? await session.data(from: url),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              let r = try? JSONDecoder().decode(IpApiCom.self, from: data),
              !(r.query ?? "").isEmpty else { return nil }
        var out = GeoResult()
        out.ip = r.query ?? ""
        out.countryCode = (r.countryCode ?? "").uppercased()
        out.city = r.city ?? ""
        out.timezoneID = r.timezone ?? ""
        out.latitude = r.lat
        out.longitude = r.lon
        out.isp = r.isp ?? ""
        out.region = r.regionName ?? ""
        out.postalCode = r.zip ?? ""
        guard !out.timezoneID.isEmpty else { return nil }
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
        var region: String?
        var postal: String?
    }

    private static func queryIpApiCo(session: URLSession) async -> GeoResult? {
        guard let url = URL(string: "https://ipapi.co/json/"),
              let (data, resp) = try? await session.data(from: url),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              let r = try? JSONDecoder().decode(IpApiCo.self, from: data),
              !(r.ip ?? "").isEmpty else { return nil }
        var out = GeoResult()
        out.ip = r.ip ?? ""
        out.countryCode = (r.country_code ?? "").uppercased()
        out.city = r.city ?? ""
        out.timezoneID = r.timezone ?? ""
        out.languages = (r.languages ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        out.language = out.languages.first ?? ""
        out.latitude = r.latitude
        out.longitude = r.longitude
        out.isp = r.org ?? ""
        out.region = r.region ?? ""
        out.postalCode = r.postal ?? ""
        guard !out.timezoneID.isEmpty || !out.language.isEmpty else { return nil }
        return out
    }

    private struct Ifconfig: Decodable {
        var ip: String?
        var country_iso: String?
        var city: String?
        var time_zone: String?
        var asn_org: String?
    }

    private static func queryIfconfig(session: URLSession) async -> GeoResult? {
        guard let url = URL(string: "https://ifconfig.co/json"),
              let (data, resp) = try? await session.data(from: url),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              let r = try? JSONDecoder().decode(Ifconfig.self, from: data),
              !(r.ip ?? "").isEmpty else { return nil }
        var out = GeoResult()
        out.ip = r.ip ?? ""
        out.countryCode = (r.country_iso ?? "").uppercased()
        out.city = r.city ?? ""
        out.timezoneID = r.time_zone ?? ""
        out.isp = r.asn_org ?? ""
        // ifconfig 无 languages：语言留空，调用方沿用环境已存语言
        guard !out.timezoneID.isEmpty else { return nil }
        return out
    }

    // MARK: - 定位缓存（重进环境秒开）

    private static func cacheKey(_ id: UUID) -> String { "hinata.geo." + id.uuidString }

    static func cachedGeo(for profile: BrowserProfile) -> GeoResult? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(profile.id)),
              let geo = try? JSONDecoder().decode(GeoResult.self, from: data) else { return nil }
        // 超过 TTL 的缓存按没有处理：换了出口国家再进来必须重新定位，
        // 不能整场用旧国家的语言/时区（AdsPower 的 resolver 同样是 300 秒 TTL）。
        guard Date().timeIntervalSince(geo.fetchedAt) <= cacheTTL else { return nil }
        return geo
    }

    /// AdsPower 的 PublicIPResolver 缓存 TTL 为 300 秒（反编译实证）；
    /// 这里存入时打时间戳，缓存新旧以此为准。
    static let cacheTTL: TimeInterval = 300

    static func saveGeo(_ geo: GeoResult, for profile: BrowserProfile) {
        var geo = geo
        geo.fetchedAt = Date()
        if let data = try? JSONEncoder().encode(geo) {
            UserDefaults.standard.set(data, forKey: cacheKey(profile.id))
        }
    }

    static func clearCache(for id: UUID) {
        UserDefaults.standard.removeObject(forKey: cacheKey(id))
    }

}

extension GeoService {
    // MARK: 代理测试（照 AdsPower：填完代理能立刻测通不通）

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
