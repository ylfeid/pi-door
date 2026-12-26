// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

enum Aggregate { case notConfigured, enabled, disabled, error, unknown }

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var configs: [PiholeConfig]
    @Published var refreshInterval: Double {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: Keys.interval)
            scheduleTimer()
        }
    }

    @Published var offDuration: Int {
        didSet { UserDefaults.standard.set(offDuration, forKey: Keys.offDuration) }
    }

    private(set) var statuses: [UUID: InstanceStatus] = [:]
    var onStatusChange: (() -> Void)?

    private var clients: [UUID: PiholeClient] = [:]
    private var inFlight: Set<UUID> = []
    private var timer: Timer?
    private var resumeTimer: Timer?

    private enum Keys {
        static let configs = "configs"
        static let interval = "refreshInterval"
        static let offDuration = "offDuration"
    }

    init() {
        let d = UserDefaults.standard
        configs = d.data(forKey: Keys.configs)
            .flatMap { try? JSONDecoder().decode([PiholeConfig].self, from: $0) } ?? []
        let i = d.double(forKey: Keys.interval)
        refreshInterval = i > 0 ? i : 60
        offDuration = d.integer(forKey: Keys.offDuration)
    }

    func start() {
        rebuildClients()
        scheduleTimer()
        refreshAll(summary: false)
    }

    func pause() {
        timer?.invalidate(); timer = nil
        resumeTimer?.invalidate(); resumeTimer = nil
    }

    func resume() {
        scheduleTimer()
        refreshAll(summary: false)
    }

    func shutdown() async {
        pause()
        for c in clients.values { await c.logout(); c.close() }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAll(summary: false) }
        }
        t.tolerance = refreshInterval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func config(_ id: UUID) -> PiholeConfig? { configs.first { $0.id == id } }

    @discardableResult
    func addConfig() -> PiholeConfig {
        var c = PiholeConfig()
        if !configs.isEmpty { c.name = "Pi-hole \(configs.count + 1)" }
        configs.append(c)
        persist()
        return c
    }

    func update(_ config: PiholeConfig, password: String) {
        guard let idx = configs.firstIndex(where: { $0.id == config.id }) else { return }
        Keychain.save(password, account: config.id.uuidString)
        configs[idx] = config
        persist()
        resetClient(config.id)
    }

    func remove(_ id: UUID) {
        configs.removeAll { $0.id == id }
        Keychain.delete(id.uuidString)
        persist()
        if let c = clients.removeValue(forKey: id) {
            Task { await c.logout(); c.close() }
        }
        statuses[id] = nil
        onStatusChange?()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(configs) {
            UserDefaults.standard.set(data, forKey: Keys.configs)
        }
    }

    private func rebuildClients() {
        for c in configs where clients[c.id] == nil { makeClient(c) }
    }

    private func resetClient(_ id: UUID) {
        if let old = clients.removeValue(forKey: id) {
            Task { await old.logout(); old.close() }
        }
        statuses[id] = nil
        if let c = config(id) { makeClient(c) }
        onStatusChange?()
        refresh(id, summary: true)
    }

    private func makeClient(_ c: PiholeConfig) {
        do {
            clients[c.id] = try PiholeClient(config: c, password: Keychain.read(c.id.uuidString) ?? "")
        } catch {
            statuses[c.id] = InstanceStatus(error: error.localizedDescription)
        }
    }

    func refreshAll(summary: Bool) {
        for c in configs { refresh(c.id, summary: summary) }
    }

    private func refresh(_ id: UUID, summary: Bool) {
        guard let client = clients[id], !inFlight.contains(id) else { return }
        inFlight.insert(id)
        Task {
            defer { inFlight.remove(id) }
            var s = statuses[id] ?? InstanceStatus()
            do {
                if summary {
                    async let details: (Summary, SystemInfo?)? = try? client.details()
                    s.blocking = try await client.blocking()
                    if let (sum, sys) = await details { s.summary = sum; s.system = sys }
                } else {
                    s.blocking = try await client.blocking()
                }
                s.error = nil
            } catch {
                s.error = error.localizedDescription
                s.blocking = nil
            }
            guard clients[id] === client else { return }
            statuses[id] = s
            statusChanged()
        }
    }

    func setBlocking(_ enabled: Bool, seconds: Int? = nil, ids: [UUID]? = nil) {
        for id in ids ?? configs.map(\.id) {
            guard let client = clients[id] else { continue }
            Task {
                var s = statuses[id] ?? InstanceStatus()
                do {
                    s.blocking = try await client.setBlocking(enabled, seconds: seconds)
                    s.error = nil
                } catch {
                    s.error = error.localizedDescription
                }
                guard clients[id] === client else { return }
                statuses[id] = s
                statusChanged()
            }
        }
    }

    private func statusChanged() {
        scheduleResumeCheck()
        onStatusChange?()
    }

    private func scheduleResumeCheck() {
        resumeTimer?.invalidate(); resumeTimer = nil
        let next = statuses.values.compactMap { s -> Date? in
            if case .disabled(let until?) = s.blocking { return until }
            return nil
        }.min()
        guard let next else { return }
        let t = Timer(fire: next.addingTimeInterval(2), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAll(summary: false) }
        }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        resumeTimer = t
    }

    var aggregate: Aggregate {
        if configs.isEmpty { return .notConfigured }
        let list = configs.map { statuses[$0.id] }
        if list.contains(where: { if case .disabled = $0?.blocking { return true }; return false }) { return .disabled }
        if list.contains(where: { $0?.error != nil }) { return .error }
        if list.allSatisfy({ $0?.blocking == .enabled }) { return .enabled }
        return .unknown
    }
}
