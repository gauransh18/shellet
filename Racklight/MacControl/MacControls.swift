import Foundation
import Observation

/// Everything the control panel shows for one Mac, over one SSH connection that
/// lives as long as the panel is open. Refreshes when asked (opening the panel,
/// pull to refresh), never in the background.
@MainActor
@Observable
final class MacControls {
    enum Phase: Equatable {
        case idle
        case connecting
        case ready
        case failed(String)
    }

    let machine: Machine

    private(set) var phase: Phase = .idle
    private(set) var isRefreshing = false
    private(set) var battery: MacBattery?
    private(set) var volume: MacVolume?
    private(set) var bluetooth: [BluetoothDevice] = []
    private(set) var apps: [MacApp] = []
    private(set) var system = MacSystem()
    /// Paths of the apps pinned to the App Shelf for this Mac.
    private(set) var shelf: [String] = []
    /// A short note after an action ("Restarting…"), or why it failed.
    private(set) var notice: Notice?

    struct Notice: Equatable, Identifiable {
        let id = UUID()
        var text: String
        var isError: Bool
    }

    @ObservationIgnored private var link: MacLink?
    @ObservationIgnored private var volumeTask: Task<Void, Never>?

    init(machine: Machine) {
        self.machine = machine
        shelf = UserDefaults.standard.stringArray(forKey: Self.shelfKey(machine.id)) ?? []
    }

    var shelfApps: [MacApp] {
        shelf.map { path in apps.first { $0.path == path } ?? MacApp(path: path) }
    }

    // MARK: Connection

    /// `username` overrides the machine's saved one (typed in the panel's sign-in).
    func connect(password: String, username: String? = nil) async {
        guard link == nil, phase != .connecting else { return }
        phase = .connecting
        do {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "rlMockMac") {
                link = MockMacLink()
                phase = .ready
                await refresh()
                return
            }
            #endif
            link = try await SSHMacLink.connect(host: machine.host,
                                                username: (username?.isEmpty == false ? username : nil) ?? machine.username,
                                                password: password,
                                                machineID: machine.id)
            phase = .ready
            await refresh()
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func disconnect() {
        volumeTask?.cancel()
        let link = link
        self.link = nil
        phase = .idle
        Task { await link?.close() }
    }

    // MARK: Reading

    func refresh() async {
        guard let link, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        async let batteryText = try? link.run(MacCommands.battery)
        async let volumeText = try? link.run(MacCommands.volume)
        async let bluetoothText = try? link.run(MacCommands.bluetooth)
        async let appsText = try? link.run(MacCommands.apps)
        async let systemText = try? link.run(MacCommands.system)

        battery = await batteryText.flatMap(MacCommands.parseBattery)
        volume = await volumeText.map(MacCommands.parseVolume)
        bluetooth = await bluetoothText.map(MacCommands.parseBluetooth) ?? []
        apps = await appsText.map(MacCommands.parseApps) ?? []
        system = await systemText.map(MacCommands.parseSystem) ?? MacSystem()
    }

    // MARK: Actions

    /// Follows the slider: sends the latest value at most every ~150 ms.
    func setVolume(_ level: Int) {
        volume?.level = level
        volumeTask?.cancel()
        volumeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let link = self?.link else { return }
            _ = try? await link.run(MacCommands.setVolume(level))
        }
    }

    func toggleMute() async {
        guard let link, var current = volume else { return }
        current.muted.toggle()
        volume = current
        if (try? await link.run(MacCommands.setMuted(current.muted))) == nil {
            volume?.muted.toggle()
            notice = Notice(text: "Couldn't change mute on the Mac.", isError: true)
        }
    }

    func perform(_ action: MacPowerAction) async {
        guard let link else { return }
        do {
            _ = try await link.run(MacCommands.power(action))
            let done: String = switch action {
            case .sleep: "\(machine.name) is going to sleep."
            case .displayOff: "\(machine.name)'s display is off."
            case .restart: "\(machine.name) is restarting."
            case .shutDown: "\(machine.name) is shutting down."
            }
            notice = Notice(text: done, isError: false)
            if action == .sleep || action == .restart || action == .shutDown { disconnect() }
        } catch {
            let blocked = action == .restart || action == .shutDown
            notice = Notice(text: blocked ? (MacLinkError.blockedByPermissions.errorDescription ?? "")
                                          : "Couldn't \(action.title.lowercased()) \(machine.name).",
                            isError: true)
        }
    }

    func launch(_ app: MacApp) async {
        guard let link else { return }
        if (try? await link.run(MacCommands.launch(app))) != nil {
            notice = Notice(text: "Opened \(app.name).", isError: false)
        } else {
            notice = Notice(text: "Couldn't open \(app.name). Someone has to be logged in on the Mac.", isError: true)
        }
    }

    func togglePinned(_ app: MacApp) {
        if let index = shelf.firstIndex(of: app.path) {
            shelf.remove(at: index)
        } else {
            shelf.append(app.path)
        }
        UserDefaults.standard.set(shelf, forKey: Self.shelfKey(machine.id))
    }

    func isPinned(_ app: MacApp) -> Bool { shelf.contains(app.path) }

    func clearNotice() { notice = nil }

    private static func shelfKey(_ id: UUID) -> String { "shelf.\(id.uuidString)" }

    /// Called when a machine is removed.
    static func forget(_ id: UUID) {
        UserDefaults.standard.removeObject(forKey: shelfKey(id))
        SSHMacLink.forgetHostKey(for: id)
    }
}

#if DEBUG
/// Canned Mac output for screenshots and UI work without a real Mac
/// (`-rlMockMac YES`). Actions succeed and change nothing.
final class MockMacLink: MacLink {
    func run(_ command: String) async throws -> String {
        try? await Task.sleep(for: .milliseconds(250))
        switch command {
        case MacCommands.battery:
            return #"{"SPPowerDataType":[{"_name":"spbattery_information","sppower_battery_charge_info":{"sppower_battery_is_charging":"TRUE","sppower_battery_fully_charged":"FALSE","sppower_battery_state_of_charge":76},"sppower_battery_health_info":{"sppower_battery_cycle_count":289,"sppower_battery_health":"Good","sppower_battery_health_maximum_capacity":"94%"}}]}"#
        case MacCommands.volume:
            return "output volume:42, input volume:50, alert volume:100, output muted:false"
        case MacCommands.bluetooth:
            return #"{"SPBluetoothDataType":[{"device_connected":[{"Magic Keyboard":{"device_minorType":"Keyboard","device_batteryLevelMain":"35%"}},{"Magic Mouse":{"device_minorType":"Mouse","device_batteryLevelMain":"72%"}}],"device_not_connected":[{"AirPods Max":{"device_minorType":"Headphones"}},{"Studio Speakers":{"device_minorType":"Speaker"}}]}]}"#
        case MacCommands.apps:
            return ["Safari", "Mail", "Music", "Notes", "Xcode", "Terminal", "Final Cut Pro", "Logic Pro"]
                .map { "/Applications/\($0).app" }.joined(separator: "\n")
        case MacCommands.system:
            return "26.1\n10:01  up 3 days,  4:12, 2 users, load averages: 1.2 1.1 1.0"
        default:
            return ""
        }
    }

    func close() async {}
}
#endif
