import Foundation

/// One block on the Dashboard. The raw values are what's saved, so don't rename them.
enum DashboardSection: String, CaseIterable, Codable, Identifiable {
    case macStats, connection, quickKeys, keepAwake, power, sound, brightness, battery, bluetooth, appShelf, options

    var id: String { rawValue }

    var title: String {
        switch self {
        case .macStats: "This Mac"
        case .connection: "Connection"
        case .quickKeys: "Quick keys"
        case .keepAwake: "Keep awake"
        case .power: "Power"
        case .sound: "Sound"
        case .brightness: "Brightness"
        case .battery: "Battery"
        case .bluetooth: "Bluetooth"
        case .appShelf: "App Shelf"
        case .options: "Screen & trackpad"
        }
    }

    var symbol: String {
        switch self {
        case .macStats: "gauge.with.dots.needle.33percent"
        case .connection: "antenna.radiowaves.left.and.right"
        case .quickKeys: "command"
        case .keepAwake: "cup.and.saucer"
        case .power: "power"
        case .sound: "speaker.wave.2"
        case .brightness: "sun.max"
        case .battery: "battery.75percent"
        case .bluetooth: "dot.radiowaves.left.and.right"
        case .appShelf: "square.grid.2x2"
        case .options: "slider.horizontal.3"
        }
    }

    /// Needs Remote Login on a Mac (the rest work for any computer).
    var isMacOnly: Bool {
        switch self {
        case .connection, .quickKeys, .options: false
        default: true
        }
    }
}

/// The Dashboard's order and hidden sections for one computer.
struct DashboardLayout: Codable, Equatable {
    var order: [DashboardSection]
    var hidden: Set<DashboardSection>

    static let standard = DashboardLayout(order: DashboardSection.allCases, hidden: [])

    /// Shown sections in order, for this kind of computer.
    func visible(isMac: Bool) -> [DashboardSection] {
        order.filter { !hidden.contains($0) && (isMac || !$0.isMacOnly) }
    }

    /// Sections added in a later version go at the end; unknown ones are dropped.
    fileprivate func merged() -> DashboardLayout {
        var order = self.order.filter(DashboardSection.allCases.contains)
        order += DashboardSection.allCases.filter { !order.contains($0) }
        return DashboardLayout(order: order, hidden: hidden)
    }
}

/// Saves each computer's Dashboard layout on this device.
enum DashboardLayoutStore {
    private static func key(_ machineID: UUID?) -> String {
        "dashboard.layout.\(machineID?.uuidString ?? "default")"
    }

    static func load(_ machineID: UUID?) -> DashboardLayout {
        guard let data = UserDefaults.standard.data(forKey: key(machineID)),
              let layout = try? JSONDecoder().decode(DashboardLayout.self, from: data) else { return .standard }
        return layout.merged()
    }

    static func save(_ layout: DashboardLayout, for machineID: UUID?) {
        if layout == .standard {
            UserDefaults.standard.removeObject(forKey: key(machineID))
        } else if let data = try? JSONEncoder().encode(layout) {
            UserDefaults.standard.set(data, forKey: key(machineID))
        }
    }

    static func forget(_ machineID: UUID) {
        UserDefaults.standard.removeObject(forKey: key(machineID))
    }
}
