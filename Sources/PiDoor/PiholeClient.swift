import Foundation

@MainActor
final class PiholeClient {
    let config: PiholeConfig
    private let password: String
    private let base: URL
    private let session: URLSession

    private var sid: String?
    private var authed = false
    private var authTask: Task<Void, Error>?

    init(config: PiholeConfig, password: String) throws {
        guard let base = config.baseURL else { throw PiholeError.invalidAddress }
        self.config = config
        self.password = password
        self.base = base

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 10
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpMaximumConnectionsPerHost = 2
        cfg.waitsForConnectivity = false
        session = URLSession(configuration: cfg,
                             delegate: config.allowSelfSigned ? TrustAnyCertificate() : nil,
                             delegateQueue: nil)
    }

    var adminURL: URL { base.appendingPathComponent("admin/") }

    func close() {
        session.finishTasksAndInvalidate()
    }

    func blocking() async throws -> BlockingState {
        switch config.apiVersion {
        case .v6:
            return try parseBlocking(await v6("GET", "api/dns/blocking"))
        case .v5:
            return try parseV5Status(await v5(["status": nil]), seconds: nil)
        }
    }

    func details() async throws -> (Summary, SystemInfo?) {
        switch config.apiVersion {
        case .v6:
            async let paddReq = v6("GET", "api/padd")
            async let systemReq = v6("GET", "api/info/system")
            async let tailscaleReq = tailscaleIP()
            let padd = try await paddReq
            let system = try? await systemReq
            guard let q = padd["queries"] as? [String: Any] else { throw PiholeError.badResponse }
            let summary = Summary(queries: int(q["total"]),
                                  blocked: int(q["blocked"]),
                                  percentBlocked: double(q["percent_blocked"]),
                                  domainsOnList: int(padd["gravity_size"]))

            var info = SystemInfo()
            info.tailscaleIP = await tailscaleReq
            if let sensors = padd["sensors"] as? [String: Any] {
                info.temperature = (sensors["cpu_temp"] as? NSNumber)?.doubleValue
                info.temperatureUnit = sensors["unit"] as? String ?? "C"
            }
            if info.temperature == nil, hasSensorList != false {
                info.temperature = await temperatureFromSensorList()
            }
            if let sys = system?["system"] as? [String: Any] {
                if let cpu = sys["cpu"] as? [String: Any], let total = (cpu["%cpu"] as? NSNumber)?.doubleValue, total >= 0 {
                    let cores = max(1, int(cpu["nprocs"]))
                    info.cpuPercent = min(100, total / Double(cores))
                }
                let ram = (sys["memory"] as? [String: Any])?["ram"] as? [String: Any]
                info.memoryPercent = (ram?["%used"] as? NSNumber)?.doubleValue
            }
            return (summary, info)
        case .v5:
            let json = try await v5(["summaryRaw": nil])
            guard json["dns_queries_today"] != nil else { throw PiholeError.unauthorized }
            return (Summary(queries: int(json["dns_queries_today"]),
                            blocked: int(json["ads_blocked_today"]),
                            percentBlocked: double(json["ads_percentage_today"]),
                            domainsOnList: int(json["domains_being_blocked"])), nil)
        }
    }

    func setBlocking(_ enabled: Bool, seconds: Int?) async throws -> BlockingState {
        switch config.apiVersion {
        case .v6:
            let body: [String: Any] = ["blocking": enabled,
                                       "timer": enabled ? NSNull() : (seconds.map { $0 as Any } ?? NSNull())]
            return try parseBlocking(await v6("POST", "api/dns/blocking", body: body))
        case .v5:
            let params: [String: String?] = enabled ? ["enable": nil]
                : ["disable": seconds.map(String.init)]
            return try parseV5Status(await v5(params), seconds: enabled ? nil : seconds)
        }
    }

    func logout() async {
        guard config.apiVersion == .v6, let sid else { return }
        var req = URLRequest(url: base.appendingPathComponent("api/auth"), timeoutInterval: 2)
        req.httpMethod = "DELETE"
        req.setValue(sid, forHTTPHeaderField: "X-FTL-SID")
        _ = try? await session.data(for: req)
        self.sid = nil
        authed = false
    }

    private var cachedTailscaleIP: String?

    private func tailscaleIP() async -> String? {
        if let cachedTailscaleIP { return cachedTailscaleIP }
        guard let json = try? await v6("GET", "api/network/interfaces"),
              let interfaces = json["interfaces"] as? [[String: Any]] else { return nil }
        cachedTailscaleIP = Self.findTailscaleIP(in: interfaces)
        return cachedTailscaleIP
    }

    static func findTailscaleIP(in interfaces: [[String: Any]]) -> String? {
        func address(of interface: [String: Any]) -> String? {
            (interface["addresses"] as? [[String: Any]] ?? [])
                .compactMap { ($0["local"] ?? $0["address"]) as? String }
                .first {
                    let parts = $0.split(separator: ".").compactMap { Int($0) }
                    return parts.count == 4 && parts[0] == 100 && (64...127).contains(parts[1])
                }
        }
        let named = interfaces.filter { ($0["name"] as? String)?.hasPrefix("tailscale") == true }
        return (named + interfaces).lazy.compactMap(address).first
    }

    private var hasSensorList: Bool?

    private func temperatureFromSensorList() async -> Double? {
        guard let json = try? await v6("GET", "api/info/sensors"),
              let list = (json["sensors"] as? [String: Any])?["list"] as? [[String: Any]] else { return nil }
        let preferred = ["coretemp", "k10temp", "cpu_thermal", "cpu-thermal", "soc_thermal", "zenpower", "acpitz"]
        let ranked = list.sorted {
            (preferred.firstIndex(of: $0["name"] as? String ?? "") ?? 99) <
            (preferred.firstIndex(of: $1["name"] as? String ?? "") ?? 99)
        }
        for sensor in ranked {
            if let temps = sensor["temps"] as? [[String: Any]],
               let v = temps.compactMap({ ($0["value"] as? NSNumber)?.doubleValue }).first {
                hasSensorList = true
                return v
            }
        }
        hasSensorList = false
        return nil
    }

    private func v6(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        if !authed && !password.isEmpty { try await authenticate() }
        var (data, code) = try await send(method, path, body: body)
        if code == 401 && !password.isEmpty {
            authed = false
            sid = nil
            try await authenticate()
            (data, code) = try await send(method, path, body: body)
        }
        if code == 401 { throw password.isEmpty ? PiholeError.passwordRequired : PiholeError.unauthorized }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(code) else {
            let msg = (json?["error"] as? [String: Any])?["message"] as? String
            throw code == 404 ? PiholeError.badResponse : PiholeError.http(code, msg)
        }
        guard let json else { throw PiholeError.badResponse }
        return json
    }

    private func authenticate() async throws {
        if let authTask { return try await authTask.value }
        let task = Task { @MainActor in
            defer { self.authTask = nil }
            let (data, code) = try await self.send("POST", "api/auth", body: ["password": self.password], withSID: false)
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let s = json?["session"] as? [String: Any]
            if code == 404 { throw PiholeError.badResponse }
            if code == 429 { throw PiholeError.http(429, "Too many login attempts, try later") }
            if s?["valid"] as? Bool == true {
                self.sid = s?["sid"] as? String
                self.authed = true
                return
            }
            if s?["totp"] as? Bool == true { throw PiholeError.totpRequired }
            if code == 401 || s != nil { throw PiholeError.unauthorized }
            throw PiholeError.http(code, nil)
        }
        authTask = task
        try await task.value
    }

    private func send(_ method: String, _ path: String, body: [String: Any]?, withSID: Bool = true) async throws -> (Data, Int) {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if withSID, let sid { req.setValue(sid, forHTTPHeaderField: "X-FTL-SID") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return try await perform(req)
    }

    private func parseBlocking(_ json: [String: Any]) throws -> BlockingState {
        guard let state = json["blocking"] as? String else { throw PiholeError.badResponse }
        switch state {
        case "enabled": return .enabled
        case "disabled":
            let timer = json["timer"] as? Double
            return .disabled(until: timer.map { Date().addingTimeInterval($0) })
        default: return .unknown
        }
    }

    private func v5(_ params: [String: String?]) async throws -> [String: Any] {
        var comps = URLComponents(url: base.appendingPathComponent("admin/api.php"), resolvingAgainstBaseURL: false)!
        var items = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        if !password.isEmpty { items.append(URLQueryItem(name: "auth", value: password)) }
        comps.queryItems = items
        guard let url = comps.url else { throw PiholeError.invalidAddress }
        let (data, code) = try await perform(URLRequest(url: url))
        guard (200..<300).contains(code) else {
            throw code == 404 ? PiholeError.badResponse : PiholeError.http(code, nil)
        }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw password.isEmpty ? PiholeError.passwordRequired : PiholeError.unauthorized
        }
        return json
    }

    private func parseV5Status(_ json: [String: Any], seconds: Int?) throws -> BlockingState {
        switch json["status"] as? String {
        case "enabled": return .enabled
        case "disabled": return .disabled(until: seconds.map { Date().addingTimeInterval(Double($0)) })
        case nil: throw password.isEmpty ? PiholeError.passwordRequired : PiholeError.unauthorized
        default: return .unknown
        }
    }

    private func perform(_ req: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, resp) = try await session.data(for: req)
            return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let e as URLError {
            switch e.code {
            case .cannotFindHost, .dnsLookupFailed: throw PiholeError.network("Can't find \(base.host ?? "host")")
            case .cannotConnectToHost: throw PiholeError.network("Connection refused")
            case .timedOut: throw PiholeError.network("Timed out")
            case .notConnectedToInternet: throw PiholeError.network("Offline")
            case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
                 .serverCertificateHasBadDate, .secureConnectionFailed:
                throw PiholeError.network("Untrusted certificate")
            default: throw PiholeError.network(e.localizedDescription)
            }
        }
    }

    private func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? Int(v as? String ?? "") ?? 0 }
    private func double(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? Double(v as? String ?? "") ?? 0 }
}

private final class TrustAnyCertificate: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge)
        async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            return (.useCredential, URLCredential(trust: trust))
        }
        return (.performDefaultHandling, nil)
    }
}
