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
    private(set) var stats = MacStats()
    private(set) var audioOutputs: [AudioOutput] = []
    private(set) var audioTool: AudioOutputTool = .unavailable
    private(set) var isSwitchingOutput = false
    private(set) var displays: [MacDisplay] = []
    /// False when the Mac lacks the developer tools the brightness script needs.
    private(set) var brightnessAvailable = true
    /// m1ddc (or Racklight Tools) is installed, so monitors can be dimmed over DDC.
    private(set) var hasM1ddc = false
    /// The Racklight Tools version on the Mac; nil when not installed (or not checked).
    private(set) var toolsVersion: Int?
    /// Whether the last refresh managed to check for Racklight Tools.
    private(set) var toolsChecked = false
    private(set) var isInstallingTools = false

    var toolsOutdated: Bool { (toolsVersion ?? .max) < RacklightTools.bundledVersion }

    var currentOutput: AudioOutput? { audioOutputs.first(where: \.isCurrent) }
    /// True while Racklight's own `caffeinate` is keeping the display awake.
    private(set) var keptAwake = false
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
    @ObservationIgnored private var brightnessTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var monitorVolumeTasks: [String: Task<Void, Never>] = [:]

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

        async let awakeText = try? link.run(MacCommands.isKeptAwake)
        async let outputsText = try? link.run(MacCommands.audioOutputs())
        async let brightnessText = try? link.run(MacCommands.brightness())
        async let toolsText = try? link.run(RacklightTools.status)
        battery = await batteryText.flatMap(MacCommands.parseBattery)
        keptAwake = await awakeText?.contains("yes") ?? false
        if let text = await outputsText {
            (audioTool, audioOutputs) = MacCommands.parseAudioOutputs(text)
        }
        if let text = await brightnessText {
            let parsed = MacCommands.parseBrightness(text)
            brightnessAvailable = parsed.scriptAvailable
            hasM1ddc = parsed.m1ddc
            displays = parsed.displays
        }
        if let text = await toolsText {
            toolsVersion = RacklightTools.parseVersion(text)
            toolsChecked = true
        }
        volume = await volumeText.map(MacCommands.parseVolume)
        bluetooth = await bluetoothText.map(MacCommands.parseBluetooth) ?? []
        apps = await appsText.map(MacCommands.parseApps) ?? []
        system = await systemText.map(MacCommands.parseSystem) ?? MacSystem()
    }

    /// CPU, memory, disk and load. Called every few seconds while the Dashboard is
    /// on screen, never in the background.
    func refreshStats() async {
        guard let link else { return }
        if let text = try? await link.run(MacCommands.stats) {
            stats = MacCommands.parseStats(text)
        }
    }

    // MARK: Racklight Tools

    /// Copies Racklight Tools to the Mac (or replaces an older copy), then reads
    /// everything again so the controls it unlocks appear. Only on the user's tap.
    func installTools() async {
        guard let link, !isInstallingTools else { return }
        guard let archive = RacklightTools.archive else {
            notice = Notice(text: "This copy of Racklight doesn't include its Mac tools.", isError: true)
            return
        }
        isInstallingTools = true
        defer { isInstallingTools = false }
        do {
            guard try await link.run(RacklightTools.prepare).contains("ready") else { throw MacLinkError.commandFailed }
            try await link.upload(archive, to: RacklightTools.folder + "/.racklight-tool.gz")
            let output = try await link.run(RacklightTools.finish)
            guard let version = RacklightTools.parseVersion(output) else { throw MacLinkError.commandFailed }
            toolsVersion = version
            Haptics.success()
            notice = Notice(text: "Racklight Tools installed on \(machine.name).", isError: false)
        } catch {
            Haptics.error()
            notice = Notice(text: "Couldn't install Racklight Tools on \(machine.name).", isError: true)
        }
        await refresh()
    }

    func removeTools() async {
        guard let link else { return }
        let output = (try? await link.run(RacklightTools.remove)) ?? ""
        if output.contains("removed") {
            toolsVersion = nil
            notice = Notice(text: "Racklight Tools removed from \(machine.name).", isError: false)
        } else {
            notice = Notice(text: "Couldn't remove Racklight Tools.", isError: true)
        }
        await refresh()
    }

    /// Follows the slider: sends the latest value at most every ~150 ms per display.
    func setBrightness(_ level: Double, for display: MacDisplay) {
        guard let index = displays.firstIndex(where: { $0.id == display.id }) else { return }
        displays[index].brightness = level
        brightnessTasks[display.id]?.cancel()
        brightnessTasks[display.id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let link = self?.link else { return }
            guard let command = MacCommands.setBrightness(level, for: display) else { return }
            let result = (try? await link.run(command)) ?? ""
            // DisplayServices prints "ok"; m1ddc prints "Writing N".
            if !result.contains("ok") && !result.contains("Writing") {
                self?.notice = Notice(text: "Couldn't change the brightness of \(display.name).", isError: true)
            }
        }
    }

    /// Monitors with speakers whose volume m1ddc can set. When the Mac's outputs are
    /// known, only monitors that are one of them (macOS names them after the monitor).
    var monitorSpeakers: [MacDisplay] {
        displays.filter { display in
            display.volume != nil
                && (audioOutputs.isEmpty || audioOutputs.contains { $0.name == display.name })
        }
    }

    /// Follows the slider like `setBrightness`, setting the monitor's own volume.
    func setMonitorVolume(_ level: Double, for display: MacDisplay) {
        guard let index = displays.firstIndex(where: { $0.id == display.id }) else { return }
        displays[index].volume = level
        monitorVolumeTasks[display.id]?.cancel()
        monitorVolumeTasks[display.id] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let link = self?.link else { return }
            guard let command = MacCommands.setMonitorVolume(level, for: display) else { return }
            let result = (try? await link.run(command)) ?? ""
            if !result.contains("Writing") {
                self?.notice = Notice(text: "Couldn't change the volume of \(display.name).", isError: true)
            }
        }
    }

    /// Switches the Mac's sound output, then reads the volume again (it's per output).
    func switchOutput(to output: AudioOutput) async {
        guard let link, !output.isCurrent, !isSwitchingOutput else { return }
        isSwitchingOutput = true
        defer { isSwitchingOutput = false }
        let previous = audioOutputs
        // Show the choice straight away; put it back if the Mac says no.
        for index in audioOutputs.indices { audioOutputs[index].isCurrent = audioOutputs[index].id == output.id }
        let result = (try? await link.run(MacCommands.audioOutputs(switchTo: output.id))) ?? ""
        let worked = audioTool == .switchAudioSource ? !result.contains("#none") : result.contains("ok")
        if worked {
            notice = Notice(text: "Sound now plays on \(output.name).", isError: false)
        } else {
            audioOutputs = previous
            notice = Notice(text: "Couldn't switch the sound to \(output.name).", isError: true)
        }
        if let text = try? await link.run(MacCommands.volume) { volume = MacCommands.parseVolume(text) }
        if let text = try? await link.run(MacCommands.audioOutputs()) {
            (audioTool, audioOutputs) = MacCommands.parseAudioOutputs(text)
        }
    }

    func setKeepAwake(_ on: Bool) async {
        guard let link else { return }
        keptAwake = on
        if (try? await link.run(on ? MacCommands.keepAwake : MacCommands.allowSleep)) == nil {
            keptAwake = !on
            notice = Notice(text: "Couldn't change that on the Mac.", isError: true)
        }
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
        DashboardLayoutStore.forget(id)
    }
}

#if DEBUG
/// Canned Mac output for screenshots and UI work without a real Mac
/// (`-rlMockMac YES`). Actions succeed and change nothing.
final class MockMacLink: MacLink {
    /// Without Racklight Tools the mock Mac has no m1ddc either, so the install
    /// offer shows.
    private var toolsInstalled = false

    func upload(_ data: Data, to path: String) async throws {
        try? await Task.sleep(for: .milliseconds(400))
    }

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
        case MacCommands.stats:
            return "Load Avg: 1.87, 2.20, 2.49\nCPU usage: 13.42% user, 9.74% sys, 76.84% idle\nPhysMem: 17G used (3934M wired), 7G unused.\n#df\n/dev/disk3s1s1   971350180  13437036  414006316    49%  486811 140063160    0%   /\n#mem\n25769803776\nMac16,8"
        case MacCommands.isKeptAwake:
            return "no"
        case MacCommands.brightness():
            let displays = "#swift\nRLB\t1\t1\t0.62\t1512x982\nRLB\t3\t0\t-1\t2560x1440\nRLB\t17\t0\t-1\t1135x789"
            return toolsInstalled
                ? displays + "\n#m1ddc\nRLD\t1\t40\t100\tXV272U F3\tB6194C66-9517-4244-A813-E7F8A6F8AFA5\t30\t100"
                : displays
        case MacCommands.audioOutputs():
            return "#swift\nRL\t112\t0\t0\tXV272U F3\nRL\t98\t1\t1\tMacBook Pro Speakers\nRL\t140\t0\t1\tAirPods Pro"
        case RacklightTools.status:
            return toolsInstalled ? "racklight-tool \(RacklightTools.bundledVersion)" : "none"
        case RacklightTools.prepare:
            return "ready"
        case RacklightTools.finish:
            toolsInstalled = true
            return "racklight-tool \(RacklightTools.bundledVersion)"
        case RacklightTools.remove:
            toolsInstalled = false
            return "removed"
        default:
            // Brightness and volume writes answer like m1ddc.
            return command.contains(" set ") ? "Writing" : ""
        }
    }

    func close() async {}
}
#endif
