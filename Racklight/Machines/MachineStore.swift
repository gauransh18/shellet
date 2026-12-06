import Foundation
import Observation

/// Saved machines (JSON in Application Support) plus their live online status.
@MainActor
@Observable
final class MachineStore {
    enum Status: Equatable {
        case unknown
        case online(latencyMs: Double)
        case offline
    }

    /// Which address answered last time: the home one, or the away (Tailscale) one.
    enum Route: Equatable { case home, away }

    private(set) var machines: [Machine] = []
    private(set) var status: [Machine.ID: Status] = [:]
    private(set) var routes: [Machine.ID: Route] = [:]
    private(set) var isChecking = false
    /// Away-from-home addresses are part of Shellet Pro; without it only home is tried.
    var allowsAway = true

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var monitorTask: Task<Void, Never>?

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        load()
    }

    // MARK: Editing

    func save(_ machine: Machine, password: String?, rememberPassword: Bool) {
        if let index = machines.firstIndex(where: { $0.id == machine.id }) {
            machines[index] = machine
        } else {
            machines.append(machine)
        }
        if !rememberPassword {
            CredentialVault.delete(for: machine.id)
        } else if let password, !password.isEmpty {
            CredentialVault.save(password, for: machine.id)
        }
        persist()
        Task { await check(machine) }
    }

    func delete(_ machine: Machine) {
        machines.removeAll { $0.id == machine.id }
        status[machine.id] = nil
        routes[machine.id] = nil
        CredentialVault.delete(for: machine.id)
        // Its pinned apps and saved SSH host key go with it, so re-adding starts fresh.
        MacControls.forget(machine.id)
        persist()
    }

    func markConnected(_ id: Machine.ID) {
        guard let index = machines.firstIndex(where: { $0.id == id }) else { return }
        machines[index].lastConnected = .now
        persist()
    }

    func status(for machine: Machine) -> Status {
        status[machine.id] ?? .unknown
    }

    func route(for machine: Machine) -> Route? {
        routes[machine.id]
    }

    /// The machine for showing: flagged when it's being reached on its away address.
    /// Its `host` is untouched, so it's safe to edit and save.
    func marked(_ machine: Machine) -> Machine {
        var shown = machine
        shown.isAway = allowsAway && routes[machine.id] == .away && machine.hasAwayHost
        return shown
    }

    /// The machine as it should be dialled right now: with its away address in
    /// `host` when only that one answered. Never save the result; it's for connecting.
    func routed(_ machine: Machine) -> Machine {
        guard allowsAway, routes[machine.id] == .away, let away = machine.awayHost, !away.isEmpty else { return machine }
        var target = machine
        target.host = away
        return target
    }

    // MARK: Online status

    /// Re-checks every machine now, then every `interval` seconds until stopped.
    func startMonitoring(interval: Duration = .seconds(20)) {
        monitorTask?.cancel()
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkAll()
                try? await Task.sleep(for: interval)
            }
        }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    func checkAll() async {
        isChecking = true
        await withTaskGroup(of: Void.self) { group in
            for machine in machines {
                group.addTask { await self.check(machine) }
            }
        }
        isChecking = false
    }

    /// Tries the home address and, if there is one, the away address together.
    /// Home wins when both answer: on the same network it's the direct path.
    func check(_ machine: Machine) async {
        #if DEBUG
        if DemoMode.isOn {
            status[machine.id] = DemoMode.status(for: machine)
            routes[machine.id] = .home
            return
        }
        #endif
        if let (route, latency) = await Self.reach(machine, allowsAway: allowsAway) {
            status[machine.id] = .online(latencyMs: latency)
            routes[machine.id] = route
        } else {
            status[machine.id] = .offline
            routes[machine.id] = nil
        }
    }

    /// Which address answers, and how fast. Returns as soon as home answers; if
    /// only the away one has, gives home a moment more, then settles for away.
    private nonisolated static func reach(_ machine: Machine, allowsAway: Bool) async -> (Route, Double)? {
        enum Event { case home(Double?), away(Double?), settle }
        let away = allowsAway && machine.hasAwayHost ? machine.awayHost ?? "" : nil
        return await withTaskGroup(of: Event.self) { group in
            group.addTask { .home(await ReachabilityProbe.tcp(host: machine.host, port: machine.port)) }
            if let away {
                group.addTask { .away(await ReachabilityProbe.tcp(host: away, port: machine.port)) }
            }
            var awayLatency: Double?
            var homeDone = false
            while let event = await group.next() {
                switch event {
                case .home(let latency?):
                    group.cancelAll()
                    return (.home, latency)
                case .home(nil):
                    homeDone = true
                    if let awayLatency {
                        group.cancelAll()
                        return (.away, awayLatency)
                    }
                case .away(let latency):
                    awayLatency = latency
                    guard latency != nil else { break }
                    if homeDone {
                        group.cancelAll()
                        return (.away, latency!)
                    }
                    group.addTask {
                        try? await Task.sleep(for: .milliseconds(400))
                        return .settle
                    }
                case .settle:
                    group.cancelAll()
                    return awayLatency.map { (.away, $0) }
                }
            }
            return nil
        }
    }

    // MARK: Persistence

    private func load() {
        #if DEBUG
        if DemoMode.isOn {
            machines = DemoMode.machines
            return
        }
        #endif
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Machine].self, from: data) else { return }
        machines = decoded
    }

    private func persist() {
        #if DEBUG
        if DemoMode.isOn { return }
        #endif
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(machines).write(to: fileURL, options: .atomic)
        } catch {
            print("[racklight] could not save machines: \(error)")
        }
    }

    private static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "machines.json")
    }
}
