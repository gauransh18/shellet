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
