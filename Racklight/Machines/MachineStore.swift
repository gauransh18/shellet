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

    private(set) var machines: [Machine] = []
    private(set) var status: [Machine.ID: Status] = [:]
    private(set) var isChecking = false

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

    private func check(_ machine: Machine) async {
        let latency = await ReachabilityProbe.tcp(host: machine.host, port: machine.port)
        status[machine.id] = latency.map { .online(latencyMs: $0) } ?? .offline
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Machine].self, from: data) else { return }
        machines = decoded
    }

    private func persist() {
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
