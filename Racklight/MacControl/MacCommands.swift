import Foundation

// What Racklight asks a Mac, and how it reads the answers. Only built-in macOS tools
// (pmset, osascript, system_profiler, open), so nothing has to be installed on the Mac.
// The parsers are pure functions so they can be checked against real output.

struct MacBattery: Equatable {
    var percent: Int
    var isCharging: Bool
    var isFull: Bool
    var cycleCount: Int?
    /// "Good", "Normal", "Service Recommended"…
    var condition: String?
    /// "89%"
    var maximumCapacity: String?
}

struct MacVolume: Equatable {
    /// nil when the Mac has no adjustable output (e.g. HDMI without volume control).
    var level: Int?
    var muted: Bool
}

/// A sound output on the Mac (speakers, headphones, an HDMI monitor…).
struct AudioOutput: Identifiable, Equatable {
    /// CoreAudio device ID (or SwitchAudioSource's ID, the same number).
    var id: Int
    var name: String
    var isCurrent: Bool
    /// False for outputs macOS can't set the volume of (HDMI, DisplayPort);
    /// nil when the tool can't tell.
    var hasVolume: Bool?
}

/// How Racklight can switch the Mac's sound output. macOS has no built-in command.
enum AudioOutputTool: Equatable {
    /// A small CoreAudio script, run with `swift` (needs Xcode or the Command Line Tools).
    case swiftScript
    /// The free `SwitchAudioSource` tool (`brew install switchaudio-osx`).
    case switchAudioSource
    /// Neither is installed.
    case unavailable
}

/// One of the Mac's displays, for the brightness slider.
struct MacDisplay: Identifiable, Equatable {
    enum Source: Equatable {
        /// Built-in screens, through DisplayServices (CoreGraphics display ID).
        case builtIn(Int)
        /// External monitors over DDC with m1ddc (its `display list` number) and
        /// the monitor's maximum brightness value.
        /// `display` is the monitor's UUID (or m1ddc's list number when there's none).
        case ddc(display: String, max: Int)
        /// A display macOS reports but nothing here can dim (Sidecar, monitors
        /// without m1ddc). CoreGraphics display ID.
        case fixed(Int)
    }

    var source: Source
    var name: String
    /// 0…1, or nil when it can't be set.
    var brightness: Double?
    /// A monitor's own speaker volume over DDC (0…1), or nil when it doesn't answer.
    var volume: Double? = nil
    /// The monitor's highest volume value.
    var volumeMax = 100

    var id: String {
        switch source {
        case .builtIn(let id): "builtin-\(id)"
        case .ddc(let display, _): "ddc-\(display)"
        case .fixed(let id): "fixed-\(id)"
        }
    }

    var isMonitor: Bool { if case .ddc = source { true } else { false } }
}

struct BluetoothDevice: Identifiable, Equatable {
    var name: String
    var kind: String?
    var isConnected: Bool
    /// Lowest of the reported levels (main, left, right, case), as a percentage.
    var battery: Int?

    var id: String { name }

    var symbol: String {
        switch kind?.lowercased() {
        case let k? where k.contains("keyboard"): "keyboard"
        case let k? where k.contains("mouse"): "computermouse"
        case let k? where k.contains("trackpad"): "rectangle.and.hand.point.up.left"
        case let k? where k.contains("head"): "headphones"
        case let k? where k.contains("speaker"): "hifispeaker"
        case let k? where k.contains("phone"): "iphone"
        case let k? where k.contains("game"): "gamecontroller"
        default: "dot.radiowaves.left.and.right"
        }
    }
}

struct MacApp: Identifiable, Hashable {
    /// Full path, e.g. /Applications/Safari.app. Launching by path is unambiguous.
    var path: String
    var id: String { path }
    var name: String {
        let file = (path as NSString).lastPathComponent
        return file.hasSuffix(".app") ? String(file.dropLast(4)) : file
    }
}

/// Live load figures for the Dashboard.
struct MacStats: Equatable {
    /// User + system, 0…100.
    var cpuPercent: Double?
    var memoryUsedGB: Double?
    var memoryTotalGB: Double?
    var diskUsedGB: Double?
    var diskTotalGB: Double?
    /// 1-minute load average.
    var load: Double?
    /// Hardware model identifier, e.g. Mac16,8.
    var model: String?

    var memoryFraction: Double? {
        guard let used = memoryUsedGB, let total = memoryTotalGB, total > 0 else { return nil }
        return min(used / total, 1)
    }

    var diskFraction: Double? {
        guard let used = diskUsedGB, let total = diskTotalGB, total > 0 else { return nil }
        return min(used / total, 1)
    }
}

struct MacSystem: Equatable {
    var macOSVersion: String?
    /// "3 days, 4:12"
    var uptime: String?
}

enum MacPowerAction: String, CaseIterable, Identifiable {
    case sleep, displayOff, restart, shutDown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sleep: "Sleep"
        case .displayOff: "Display off"
        case .restart: "Restart"
        case .shutDown: "Shut down"
        }
    }

    var symbol: String {
        switch self {
        case .sleep: "moon.zzz"
        case .displayOff: "display"
        case .restart: "arrow.clockwise"
        case .shutDown: "power"
        }
    }

    /// Restart and shut down close apps on the Mac; ask first.
    var needsConfirmation: Bool { self == .restart || self == .shutDown }
}

enum MacCommands {
    // MARK: Commands

    static let battery = "system_profiler SPPowerDataType -json 2>/dev/null"
    static let bluetooth = "system_profiler SPBluetoothDataType -json 2>/dev/null"
    static let volume = "osascript -e 'get volume settings' 2>/dev/null"
    static let apps = "ls -1d /Applications/*.app /System/Applications/*.app /System/Applications/Utilities/*.app 2>/dev/null"
    static let system = "sw_vers -productVersion 2>/dev/null; uptime 2>/dev/null"
    /// CPU and memory from one quick `top` sample, the startup disk, total RAM and model.
    static let stats = "top -l 1 -n 0 -s 0 2>/dev/null | grep -E '^(CPU usage|PhysMem|Load Avg)'; echo '#df'; df -k / 2>/dev/null | tail -1; echo '#mem'; sysctl -n hw.memsize hw.model 2>/dev/null"
    /// Keeps the display awake for an hour; `allowSleep` ends it early.
    static let keepAwake = "nohup caffeinate -d -t 3600 >/dev/null 2>&1 &"
    static let allowSleep = "pkill -f 'caffeinate -d -t 3600' 2>/dev/null; true"
    static let isKeptAwake = "pgrep -f 'caffeinate -d -t 3600' >/dev/null && echo yes || echo no"

    // MARK: Swift scripts

    /// Runs a Swift script on the Mac, only when the developer tools are installed
    /// (checked with `xcode-select -p`: `/usr/bin/swift` without them pops an install
    /// dialog on the Mac). Prints `#swift` then the script's output, or `#none`.
    static func swiftScript(_ script: String, _ arguments: String, otherwise fallback: String = "echo '#none'") -> String {
        """
        if xcode-select -p >/dev/null 2>&1; then
          d=$(mktemp -d) && cat > "$d/run.swift" <<'RLEOF'
        \(script)
        RLEOF
          echo '#swift'; swift "$d/run.swift" \(arguments) 2>/dev/null; rm -rf "$d"
        else
          \(fallback)
        fi
        """
    }

    // MARK: Brightness

    /// Lists displays with their brightness: built-in screens through a Swift
    /// script, external monitors through m1ddc when it's installed (Homebrew puts it
    /// outside an SSH session's PATH, so its usual places are checked too).
    static func brightness() -> String {
        RacklightTools.whenInstalled(#""$T" displays"#, otherwise: brightnessFallback())
    }

    private static func brightnessFallback() -> String {
        swiftScript(brightnessScript, "list") + "\n" + #"""
        M=$(command -v m1ddc || ls /opt/homebrew/bin/m1ddc /usr/local/bin/m1ddc 2>/dev/null | head -1)
        if [ -n "$M" ]; then
          echo '#m1ddc'
          "$M" display list 2>/dev/null | while IFS= read -r line; do
            n=$(printf '%s' "$line" | sed -n 's/^\[\([0-9]*\)\].*/\1/p'); [ -n "$n" ] || continue
            name=$(printf '%s' "$line" | sed 's/^\[[0-9]*\] //; s/ ([^)]*)$//')
            v=$("$M" display "$n" get luminance 2>/dev/null) || v=-1
            x=$("$M" display "$n" max luminance 2>/dev/null) || x=100
            a=-1; b=100
            if [ "$v" != -1 ]; then
              a=$("$M" display "$n" get volume 2>/dev/null) || a=-1
              [ "$a" = -1 ] || b=$("$M" display "$n" max volume 2>/dev/null) || b=100
            fi
            uuid=$(printf '%s' "$line" | sed -n 's/.*(\([0-9A-Fa-f-]*\))$/\1/p')
            printf 'RLD\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$v" "$x" "$name" "$uuid" "$a" "$b"
          done
        fi
        """#
    }

    /// Sets one display's brightness (0…1).
    static func setBrightness(_ level: Double, for display: MacDisplay) -> String? {
        let clamped = min(max(level, 0), 1)
        switch display.source {
        case .builtIn(let id):
            let level = String(format: "%.3f", clamped)
            return RacklightTools.whenInstalled(#""$T" brightness set "# + "\(id) \(level)",
                                                otherwise: swiftScript(brightnessScript, "set \(id) \(level)"))
        case .ddc(let display, let max):
            let value = Int((clamped * Double(max)).rounded())
            return ddcSet(display, "luminance", value)
        case .fixed:
            return nil
        }
    }

    /// Sets a monitor's speaker volume (0…1) over DDC.
    static func setMonitorVolume(_ level: Double, for display: MacDisplay) -> String? {
        guard case .ddc(let target, _) = display.source else { return nil }
        let value = Int((min(max(level, 0), 1) * Double(display.volumeMax)).rounded())
        return ddcSet(target, "volume", value)
    }

    /// Racklight Tools when installed, else m1ddc. The tool only knows monitors by
    /// UUID; if it can't find this one, m1ddc gets a turn.
    private static func ddcSet(_ display: String, _ control: String, _ value: Int) -> String {
        """
        T=\(RacklightTools.path)
        { [ -x "$T" ] && "$T" ddc '\(display)' set \(control) \(value) 2>/dev/null; } || {
          M=$(command -v m1ddc || ls /opt/homebrew/bin/m1ddc /usr/local/bin/m1ddc 2>/dev/null | head -1)
          [ -n "$M" ] && "$M" display '\(display)' set \(control) \(value) 2>/dev/null
        }
        """
    }

    /// Built-in displays through DisplayServices (what the brightness keys use).
    /// External monitors and Sidecar report -1: macOS can't set them.
    private static let brightnessScript = #"""
    import Foundation
    import CoreGraphics
    typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    typealias SetBrightness = @convention(c) (UInt32, Float) -> Int32
    typealias CanChange = @convention(c) (UInt32) -> Bool
    let lib = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let lib, let pointer = dlsym(lib, name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }
    let get = symbol("DisplayServicesGetBrightness", GetBrightness.self)
    let set = symbol("DisplayServicesSetBrightness", SetBrightness.self)
    let can = symbol("DisplayServicesCanChangeBrightness", CanChange.self)
    // Same UUIDs m1ddc lists, so monitors it controls can be matched up.
    typealias MakeUUID = @convention(c) (UInt32) -> Unmanaged<CFUUID>?
    let makeUUID = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGDisplayCreateUUIDFromDisplayID")
        .map { unsafeBitCast($0, to: MakeUUID.self) }
    let args = CommandLine.arguments
    if args.count > 3, args[1] == "set", let id = UInt32(args[2]), let value = Float(args[3]), let set {
        print(set(id, max(0, min(1, value))) == 0 ? "ok" : "error")
    } else {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        if CGGetOnlineDisplayList(16, &ids, &count) != .success || count == 0 {
            ids = [CGMainDisplayID()]; count = 1
        }
        for id in ids.prefix(Int(count)) {
            var level: Float = -1
            let adjustable = (can?(id) ?? false) && (get?(id, &level) ?? -1) == 0
            let uuid = makeUUID?(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? ""
            print("RLB\t\(id)\t\(CGDisplayIsBuiltin(id) != 0 ? 1 : 0)\t\(adjustable ? level : -1)\t\(CGDisplayPixelsWide(id))x\(CGDisplayPixelsHigh(id))\t\(uuid)")
        }
    }
    """#

    /// `(displays, scriptAvailable, m1ddcInstalled)`.
    static func parseBrightness(_ text: String) -> (displays: [MacDisplay], scriptAvailable: Bool, m1ddc: Bool) {
        var builtIn: [MacDisplay] = []
        var others: [(id: Int, size: String, uuid: String)] = []
        var monitors: [MacDisplay] = []
        var monitorUUIDs: Set<String> = []
        func isUUID(_ text: String) -> Bool {
            !text.isEmpty && text.allSatisfy { $0.isHexDigit || $0 == "-" }
        }
        for line in text.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            let uuid = f.count > 5 ? f[5].uppercased() : ""
            if f.count >= 5, f[0] == "RLB", let id = Int(f[1]), let level = Double(f[3]) {
                if f[2] == "1" {
                    builtIn.append(MacDisplay(source: .builtIn(id), name: "Built-in display",
                                              brightness: level >= 0 ? level : nil))
                } else {
                    others.append((id, f[4].replacingOccurrences(of: "x", with: "×"), uuid))
                }
            } else if f.count >= 5, f[0] == "RLD", let index = Int(f[1]) {
                let max = Int(f[3]).flatMap { $0 > 0 ? $0 : nil } ?? 100
                let value = Double(f[2]).flatMap { $0 >= 0 ? min($0 / Double(max), 1) : nil }
                // A monitor that doesn't answer DDC is listed with the others.
                if let value {
                    let display = isUUID(uuid) ? uuid : String(index)
                    var monitor = MacDisplay(source: .ddc(display: display, max: max), name: f[4], brightness: value)
                    if f.count > 7, let volume = Double(f[6]), volume >= 0 {
                        monitor.volumeMax = Int(f[7]).flatMap { $0 > 0 ? $0 : nil } ?? 100
                        monitor.volume = min(volume / Double(monitor.volumeMax), 1)
                    }
                    monitors.append(monitor)
                    if isUUID(uuid) { monitorUUIDs.insert(uuid) }
                }
            }
        }
        let m1ddc = text.contains("#m1ddc")
        // External displays nothing here can dim. With m1ddc, the ones it controls
        // are already listed by name; the rest (Sidecar, monitors without DDC) remain.
        // Matched by UUID when both sides have one; otherwise by count, from the end.
        let leftover = others.allSatisfy { isUUID($0.uuid) } && monitorUUIDs.count == monitors.count
            ? others.filter { !monitorUUIDs.contains($0.uuid) }
            : Array(others.suffix(max(others.count - monitors.count, 0)))
        let fixed = leftover.map {
            MacDisplay(source: .fixed($0.id), name: "Display \($0.size)", brightness: nil)
        }
        return (builtIn + monitors + fixed, text.contains("#swift"), m1ddc)
    }

    // MARK: Sound output

    /// Lists outputs (or, with an ID, switches to it). Uses the CoreAudio script when
    /// the developer tools are installed: checked with `xcode-select -p` first,
    /// because `/usr/bin/swift` without them pops an install dialog on the Mac.
    /// Otherwise SwitchAudioSource from Homebrew, otherwise reports `#none`.
    static func audioOutputs(switchTo id: Int? = nil) -> String {
        let action = id.map { "set \($0)" } ?? "list"
        return RacklightTools.whenInstalled(#""$T" audio "# + action, otherwise: audioFallback(action: action, id: id))
    }

    private static func audioFallback(action: String, id: Int?) -> String {
        let sasArgs = id.map { "-t output -i \($0)" } ?? "-a -t output -f json; echo '#current'; \"$SAS\" -c -t output -f json"
        return swiftScript(audioScript, action, otherwise: """
        SAS=$(command -v SwitchAudioSource || ls /opt/homebrew/bin/SwitchAudioSource /usr/local/bin/SwitchAudioSource 2>/dev/null | head -1)
          if [ -n "$SAS" ]; then echo '#sas'; "$SAS" \(sasArgs); else echo '#none'; fi
        """)
    }

    /// Prints `RL<tab>id<tab>current<tab>volume<tab>name` per output, or switches the
    /// default output with `set <id>` and prints `ok`.
    private static let audioScript = #"""
    import CoreAudio
    import AudioToolbox
    func address(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    let system = AudioObjectID(kAudioObjectSystemObject)
    var defaultAddress = address(kAudioHardwarePropertyDefaultOutputDevice)
    let args = CommandLine.arguments
    if args.count > 2, args[1] == "set", var target = AudioDeviceID(args[2]) {
        let status = AudioObjectSetPropertyData(system, &defaultAddress, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &target)
        print(status == noErr ? "ok" : "error \(status)")
    } else {
        var devicesAddress = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(system, &devicesAddress, 0, nil, &size)
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(system, &devicesAddress, 0, nil, &size, &ids)
        var current = AudioDeviceID(0)
        var currentSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(system, &defaultAddress, 0, nil, &currentSize, &current)
        for id in ids {
            var streams = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
            var streamSize: UInt32 = 0
            AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize)
            guard streamSize > 0 else { continue }
            var nameAddress = address(kAudioObjectPropertyName)
            var name: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &nameSize, &name)
            var volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
            let label = (name?.takeRetainedValue() as String?) ?? "Output \(id)"
            print("RL\t\(id)\t\(id == current ? 1 : 0)\t\(AudioObjectHasProperty(id, &volume) ? 1 : 0)\t\(label)")
        }
    }
    """#

    static func parseAudioOutputs(_ text: String) -> (tool: AudioOutputTool, outputs: [AudioOutput]) {
        let lines = text.split(separator: "\n").map(String.init)
        if lines.contains("#swift") {
            let outputs = lines.compactMap { line -> AudioOutput? in
                let f = line.split(separator: "\t", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
                guard f.count == 5, f[0] == "RL", let id = Int(f[1]) else { return nil }
                return AudioOutput(id: id, name: f[4], isCurrent: f[2] == "1", hasVolume: f[3] == "1")
            }
            return (.swiftScript, outputs)
        }
        if lines.contains("#sas") {
            // JSON lines: {"name": "…", "type": "output", "id": "98", "uid": "…"}; then the current one.
            var outputs: [AudioOutput] = []
            var currentID: Int?
            var afterCurrent = false
            for line in lines {
                if line == "#current" { afterCurrent = true; continue }
                guard let data = line.data(using: .utf8),
                      let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let id = (object["id"] as? String).flatMap(Int.init) ?? object["id"] as? Int else { continue }
                if afterCurrent {
                    currentID = id
                } else {
                    outputs.append(AudioOutput(id: id, name: object["name"] as? String ?? "Output \(id)",
                                               isCurrent: false, hasVolume: nil))
                }
            }
            for index in outputs.indices where outputs[index].id == currentID { outputs[index].isCurrent = true }
            return (.switchAudioSource, outputs)
        }
        return (.unavailable, [])
    }

    static func setVolume(_ level: Int) -> String {
        let clamped = min(max(level, 0), 100)
        return "osascript -e 'set volume output volume \(clamped)' 2>/dev/null"
    }

    static func setMuted(_ muted: Bool) -> String {
        "osascript -e 'set volume output muted \(muted ? "true" : "false")' 2>/dev/null"
    }

    static func power(_ action: MacPowerAction) -> String {
        switch action {
        case .sleep: "pmset sleepnow 2>/dev/null"
        // Locks the Mac when it requires a password after the display sleeps (the default).
        case .displayOff: "pmset displaysleepnow 2>/dev/null"
        // Through System Events, like the Apple menu: apps get to ask about unsaved work.
        case .restart: "osascript -e 'tell application \"System Events\" to restart' 2>/dev/null"
        case .shutDown: "osascript -e 'tell application \"System Events\" to shut down' 2>/dev/null"
        }
    }

    static func launch(_ app: MacApp) -> String {
        "open \(shellQuoted(app.path)) 2>/dev/null"
    }

    /// Single-quotes a value for the shell: `it's` → `'it'\''s'`.
    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    // MARK: Parsers

    static func parseBattery(_ json: String) -> MacBattery? {
        guard let root = jsonObject(json),
              let entries = root["SPPowerDataType"] as? [[String: Any]],
              let entry = entries.first(where: { $0["sppower_battery_charge_info"] != nil }),
              let charge = entry["sppower_battery_charge_info"] as? [String: Any],
              let percent = intValue(charge["sppower_battery_state_of_charge"])
        else { return nil }   // Desktop Macs have no battery entry.
        let health = entry["sppower_battery_health_info"] as? [String: Any]
        return MacBattery(percent: percent,
                          isCharging: boolValue(charge["sppower_battery_is_charging"]),
                          isFull: boolValue(charge["sppower_battery_fully_charged"]),
                          cycleCount: intValue(health?["sppower_battery_cycle_count"]),
                          condition: health?["sppower_battery_health"] as? String,
                          maximumCapacity: health?["sppower_battery_health_maximum_capacity"] as? String)
    }

    static func parseBluetooth(_ json: String) -> [BluetoothDevice] {
        guard let root = jsonObject(json),
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]],
              let controller = controllers.first else { return [] }
        var devices: [BluetoothDevice] = []
        for (key, connected) in [("device_connected", true), ("device_not_connected", false)] {
            for entry in controller[key] as? [[String: Any]] ?? [] {
                for (name, value) in entry {
                    let info = value as? [String: Any] ?? [:]
                    let levels = info.filter { $0.key.hasPrefix("device_batteryLevel") }.compactMap { intValue($0.value) }
                    devices.append(BluetoothDevice(name: name,
                                                   kind: info["device_minorType"] as? String,
                                                   isConnected: connected,
                                                   battery: levels.min()))
                }
            }
        }
        // Connected first, then by name.
        return devices.sorted { ($0.isConnected ? 0 : 1, $0.name) < ($1.isConnected ? 0 : 1, $1.name) }
    }

    /// "output volume:50, input volume:27, alert volume:100, output muted:false"
    static func parseVolume(_ text: String) -> MacVolume {
        var fields: [String: String] = [:]
        for part in text.split(separator: ",") {
            let pair = part.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if pair.count == 2 { fields[pair[0]] = pair[1] }
        }
        return MacVolume(level: fields["output volume"].flatMap { Int($0) },
                         muted: fields["output muted"] == "true")
    }

    static func parseApps(_ text: String) -> [MacApp] {
        var seen = Set<String>()
        return text.split(separator: "\n")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasSuffix(".app") }
            .map { MacApp(path: $0) }
            .filter { seen.insert($0.name).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func parseStats(_ text: String) -> MacStats {
        var stats = MacStats()
        var section = ""
        var memLines: [String] = []
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") { section = line; continue }
            switch section {
            case "#df":
                // Filesystem 1K-blocks Used Available Capacity …  (APFS: used = total − available)
                let f = line.split(separator: " ", omittingEmptySubsequences: true)
                if f.count >= 4, let total = Double(f[1]), let avail = Double(f[3]) {
                    stats.diskTotalGB = total / 1_048_576
                    stats.diskUsedGB = (total - avail) / 1_048_576
                }
            case "#mem":
                memLines.append(line)
            default:
                if line.hasPrefix("CPU usage:") {
                    // "CPU usage: 3.42% user, 9.74% sys, 86.82% idle"
                    let numbers = line.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted)
                        .compactMap(Double.init)
                    if numbers.count >= 2 { stats.cpuPercent = min(numbers[0] + numbers[1], 100) }
                } else if line.hasPrefix("PhysMem:") {
                    // "PhysMem: 23G used (…), 397M unused."
                    if let usedPart = line.dropFirst(8).split(separator: "(").first {
                        stats.memoryUsedGB = gigabytes(String(usedPart))
                    }
                } else if line.hasPrefix("Load Avg:") {
                    let numbers = line.dropFirst(9).split(separator: ",")
                        .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                    stats.load = numbers.first
                }
            }
        }
        if let bytes = memLines.first.flatMap(Double.init) { stats.memoryTotalGB = bytes / 1_073_741_824 }
        if memLines.count > 1 { stats.model = memLines[1] }
        return stats
    }

    /// "23G used" → 23, "512M used" → 0.5.
    private static func gigabytes(_ text: String) -> Double? {
        let token = text.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        guard let unit = token.last, let value = Double(token.dropLast()) else { return nil }
        switch unit {
        case "T": return value * 1024
        case "G": return value
        case "M": return value / 1024
        case "K": return value / 1_048_576
        default: return nil
        }
    }

    static func parseSystem(_ text: String) -> MacSystem {
        let lines = text.split(separator: "\n").map(String.init)
        let version = lines.first.flatMap { $0.first?.isNumber == true ? $0 : nil }
        var uptime: String?
        if let line = lines.first(where: { $0.contains(" up ") }),
           let start = line.range(of: " up ")?.upperBound {
            // "10:01  up 3 days,  4:12, 2 users, load averages: …" → "3 days, 4:12"
            let rest = line[start...]
            let parts = rest.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let kept = parts.prefix { !$0.contains("user") && !$0.contains("load") }
            uptime = kept.joined(separator: ", ")
        }
        return MacSystem(macOSVersion: version, uptime: uptime)
    }

    // MARK: Helpers

    private static func jsonObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func intValue(_ value: Any?) -> Int? {
        switch value {
        case let int as Int: return int
        case let string as String: return Int(string.filter(\.isNumber))
        case let number as NSNumber: return number.intValue
        default: return nil
        }
    }

    private static func boolValue(_ value: Any?) -> Bool {
        switch value {
        case let bool as Bool: return bool
        case let string as String: return string.uppercased() == "TRUE" || string.lowercased() == "yes"
        default: return false
        }
    }
}

/// Racklight's own Mac tool (RacklightTool/ in this repo), shipped gzipped inside
/// the app. When the user taps Install, it's copied over SFTP into
/// ~/Library/Application Support/Racklight/ on the Mac. It does what otherwise
/// needs Xcode's Command Line Tools, m1ddc or SwitchAudioSource, and it only runs
/// when Racklight calls it over SSH.
enum RacklightTools {
    /// The version inside this app (`toolVersion` in RacklightTool/main.swift).
    static let bundledVersion = 1

    /// The folder, relative to the home folder (for SFTP).
    static let folder = "Library/Application Support/Shellet"
    /// The tool's path for the shell, quoted.
    static let path = #""$HOME/Library/Application Support/Shellet/shellet-tool""#

    static var archive: Data? {
        Bundle.main.url(forResource: "shellet-tool", withExtension: "gz").flatMap { try? Data(contentsOf: $0) }
    }

    /// "52 KB", for the install offer.
    static let archiveSize: String = {
        let bytes = Bundle.main.url(forResource: "shellet-tool", withExtension: "gz")
            .flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }()

    /// Runs `command` (which refers to the tool as `"$T"`) when the tool is
    /// installed, otherwise `fallback`.
    static func whenInstalled(_ command: String, otherwise fallback: String) -> String {
        "T=\(path)\nif [ -x \"$T\" ]; then\n\(command)\nelse\n\(fallback)\nfi"
    }

    /// Prints "shellet-tool N", or "none".
    static let status = "T=\(path); if [ -x \"$T\" ]; then \"$T\" version 2>/dev/null || echo broken; else echo none; fi"

    /// Also clears out the copies from when the app was called Racklight, then Hither.
    static let prepare = #"( cd "$HOME/Library/Application Support/Racklight" 2>/dev/null && rm -f racklight-tool .racklight-tool .racklight-tool.gz; rmdir "$HOME/Library/Application Support/Racklight" ) 2>/dev/null; ( cd "$HOME/Library/Application Support/Hither" 2>/dev/null && rm -f hither-tool .hither-tool .hither-tool.gz; rmdir "$HOME/Library/Application Support/Hither" ) 2>/dev/null; mkdir -p "$HOME/Library/Application Support/Shellet" && echo ready"#

    /// After the archive is uploaded as .shellet-tool.gz: unpack beside the old
    /// copy, then swap it in with a rename. Never rewrite a binary in place: on
    /// Apple silicon the kernel would kill it for a stale code signature.
    static let finish = #"""
    cd "$HOME/Library/Application Support/Shellet" && gunzip -f .shellet-tool.gz && chmod 755 .shellet-tool && mv -f .shellet-tool shellet-tool && ./shellet-tool version
    """#

    static let remove = #"""
    ( cd "$HOME/Library/Application Support/Racklight" 2>/dev/null && rm -f racklight-tool .racklight-tool .racklight-tool.gz; rmdir "$HOME/Library/Application Support/Racklight" ) 2>/dev/null; ( cd "$HOME/Library/Application Support/Hither" 2>/dev/null && rm -f hither-tool .hither-tool .hither-tool.gz; rmdir "$HOME/Library/Application Support/Hither" ) 2>/dev/null; cd "$HOME/Library/Application Support/Shellet" 2>/dev/null && rm -f shellet-tool .shellet-tool .shellet-tool.gz; rmdir "$HOME/Library/Application Support/Shellet" 2>/dev/null; echo removed
    """#

    /// The installed version from `status` or `finish` output.
    static func parseVersion(_ text: String) -> Int? {
        text.split(separator: "\n").lazy.compactMap { line -> Int? in
            let parts = line.split(separator: " ")
            guard parts.count == 2, parts[0] == "shellet-tool" else { return nil }
            return Int(parts[1])
        }.first
    }
}
