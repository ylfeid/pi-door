// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

enum APIVersion: String, Codable, CaseIterable, Identifiable {
    case v6, v5
    var id: String { rawValue }
    var label: String { self == .v6 ? "Pi-hole v6" : "Pi-hole v5" }
}

struct PiholeConfig: Codable, Identifiable, Hashable {
    var id = UUID()
    var name = "Pi-hole"
    var address = "http://pi.hole"
    var apiVersion: APIVersion = .v6
    var allowSelfSigned = false

    var baseURL: URL? {
        var s = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        if s.lowercased().hasSuffix("/admin") { s.removeLast(6) }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s + "/"), url.host != nil else { return nil }
        return url
    }
}

enum BlockingState: Equatable {
    case enabled
    case disabled(until: Date?)
    case unknown
}

struct Summary: Equatable {
    var queries: Int
    var blocked: Int
    var percentBlocked: Double
    var domainsOnList: Int
}

struct SystemInfo: Equatable {
    var cpuPercent: Double?
    var memoryPercent: Double?
    var temperature: Double?
    var temperatureUnit = "C"
}

struct InstanceStatus {
    var blocking: BlockingState?
    var summary: Summary?
    var system: SystemInfo?
    var error: String?
}

enum PiholeError: LocalizedError {
    case invalidAddress
    case unauthorized
    case passwordRequired
    case totpRequired
    case badResponse
    case http(Int, String?)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidAddress: return "Invalid address"
        case .unauthorized: return "Wrong password"
        case .passwordRequired: return "Password required"
        case .totpRequired: return "2FA is on: use an app password"
        case .badResponse: return "Unexpected response (wrong API version?)"
        case .http(let code, let msg): return msg ?? "HTTP \(code)"
        case .network(let msg): return msg
        }
    }
}
