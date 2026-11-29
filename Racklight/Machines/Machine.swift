import Foundation

/// A computer the user has saved. The password lives in the Keychain, never here.
struct Machine: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case mac, linux, raspberryPi, windows, other

        var id: String { rawValue }

        var label: String {
            switch self {
            case .mac: "Mac"
            case .linux: "Linux"
            case .raspberryPi: "Raspberry Pi"
            case .windows: "Windows"
            case .other: "Other"
            }
        }
    }

    var id = UUID()
    var name: String
    var host: String
    var port: UInt16 = 5900
    var username: String = ""
    var kind: Kind = .mac
    /// Hardware model from Bonjour `_device-info._tcp`, e.g. `Macmini9,1`.
    var model: String?
    /// Bonjour service name, used to find the machine's current address on the LAN.
    var bonjourName: String?
    /// Where to reach it away from home, e.g. its Tailscale name or 100.x address.
    /// Used only when `host` doesn't answer.
    var awayHost: String?
    var lastConnected: Date?

    /// Set on the home screen's copy when only the away address answered, so the
    /// card shows the address in use. Never saved.
    var isAway = false

    private enum CodingKeys: String, CodingKey {
        case id, name, host, port, username, kind, model, bonjourName, awayHost, lastConnected
    }

    var hasAwayHost: Bool { !(awayHost ?? "").isEmpty }

    var address: String { port == 5900 ? host : "\(host):\(port)" }

    /// Address for display: drops the `.local` suffix Bonjour names carry. Shows the
    /// away address while that's the one answering.
    var displayAddress: String {
        let shown = isAway ? (awayHost ?? host) : host
        let shortHost = shown.hasSuffix(".local") ? String(shown.dropLast(6)) : shown
        return port == 5900 ? shortHost : "\(shortHost):\(port)"
    }

    var symbolName: String { Machine.symbolName(kind: kind, model: model) }

    static func symbolName(kind: Kind, model: String?) -> String {
        if let family = model.flatMap(MacFamily.init(model:)) { return family.symbolName }
        switch kind {
        case .mac: return "desktopcomputer"
        case .linux: return "server.rack"
        case .raspberryPi: return "cpu"
        case .windows: return "pc"
        case .other: return "display"
        }
    }

    /// "Mac mini", "MacBook Pro"… from a Bonjour model string; falls back to the kind.
    static func friendlyModel(kind: Kind, model: String?) -> String {
        if let family = model.flatMap(MacFamily.init(model:)) { return family.name }
        if kind == .other, model?.hasPrefix("Mac") == true || model?.hasPrefix("iMac") == true { return "Mac" }
        return kind == .other ? "VNC" : kind.label
    }

    /// Guesses the kind from a Bonjour model string.
    static func kind(forModel model: String?) -> Kind {
        guard let model else { return .other }
        let appleFamilies = ["Mac", "iMac"]
        return appleFamilies.contains(where: model.hasPrefix) ? .mac : .other
    }
}

/// Which kind of Mac a hardware model identifier belongs to.
///
/// Intel-era identifiers name the family (`Macmini8,1`, `MacBookPro16,1`). Apple
/// silicon identifiers don't (`Mac16,8` is a 14-inch MacBook Pro), so those come from
/// a table. Identifiers newer than the table fall back to a generic Mac.
enum MacFamily {
    case mini, studio, pro, iMac, macBookAir, macBookPro, macBook

    init?(model: String) {
        let prefixes: [(String, MacFamily)] = [
            ("Macmini", .mini), ("MacBookPro", .macBookPro), ("MacBookAir", .macBookAir),
            ("MacBook", .macBook), ("iMac", .iMac), ("MacPro", .pro)
        ]
        if let match = prefixes.first(where: { model.hasPrefix($0.0) }) {
            self = match.1
        } else if let family = Self.appleSilicon[model] {
            self = family
        } else {
            return nil
        }
    }

    var name: String {
        switch self {
        case .mini: "Mac mini"
        case .studio: "Mac Studio"
        case .pro: "Mac Pro"
        case .iMac: "iMac"
        case .macBookAir: "MacBook Air"
        case .macBookPro: "MacBook Pro"
        case .macBook: "MacBook"
        }
    }

    var symbolName: String {
        switch self {
        case .mini: "macmini"
        case .studio: "macstudio"
        case .pro: "macpro.gen3"
        case .iMac: "desktopcomputer"
        case .macBookAir, .macBookPro, .macBook: "laptopcomputer"
        }
    }

    private static let appleSilicon: [String: MacFamily] = {
        var table: [String: MacFamily] = [:]
        for id in ["Mac14,3", "Mac14,12", "Mac16,10", "Mac16,11"] { table[id] = .mini }
        for id in ["Mac13,1", "Mac13,2", "Mac14,13", "Mac14,14", "Mac15,14", "Mac16,9"] { table[id] = .studio }
        for id in ["Mac14,8"] { table[id] = .pro }
        for id in ["Mac15,4", "Mac15,5", "Mac16,2", "Mac16,3"] { table[id] = .iMac }
        for id in ["Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13", "Mac16,12", "Mac16,13"] { table[id] = .macBookAir }
        for id in ["Mac14,5", "Mac14,6", "Mac14,7", "Mac14,9", "Mac14,10",
                   "Mac15,3", "Mac15,6", "Mac15,7", "Mac15,8", "Mac15,9", "Mac15,10", "Mac15,11",
                   "Mac16,1", "Mac16,5", "Mac16,6", "Mac16,7", "Mac16,8"] { table[id] = .macBookPro }
        return table
    }()
}
