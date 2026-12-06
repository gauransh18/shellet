import Darwin
import Foundation

/// Reaching a Mac away from home through Tailscale. Shellet doesn't run Tailscale
/// itself: the Tailscale app on this iPhone does, and its addresses work like any
/// other. This only notices when it's on and helps find a Mac's Tailscale address.
enum Tailscale {
    /// Whether this device has a Tailscale address right now (the Tailscale app's
    /// VPN is connected).
    static var isOn: Bool { ownAddress != nil }

    /// This device's Tailscale IPv4 address, if it has one.
    static var ownAddress: String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            if let text = string(ip), isTailscaleIP(text) { return text }
        }
        return nil
    }

    /// Tailscale hands out addresses from 100.64.0.0/10.
    static func isTailscaleIP(_ text: String) -> Bool {
        let parts = text.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return false }
        return parts[0] == 100 && (64...127).contains(parts[1])
    }

    /// Names Tailscale is likely to have given this machine: macOS registers the Mac
    /// under its local host name, lowercased ("Studio-Mac.local" is "studio-mac").
    static func candidateNames(for machine: Machine) -> [String] {
        var names: [String] = []
        let host = machine.host.lowercased()
        if host.hasSuffix(".local") { names.append(String(host.dropLast(6))) }
        for source in [machine.bonjourName, machine.name].compactMap({ $0 }) {
            let slug = source.lowercased()
                .replacingOccurrences(of: "'", with: "")
                .replacingOccurrences(of: "’", with: "")
                .map { $0.isLetter || $0.isNumber ? String($0) : "-" }
                .joined()
                .split(separator: "-").joined(separator: "-")
            if !slug.isEmpty { names.append(slug) }
        }
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    /// Looks the machine up through Tailscale's MagicDNS and returns its 100.x
    /// address, or nil if none of its likely names resolve to one.
    static func find(_ machine: Machine) async -> String? {
        for name in candidateNames(for: machine) {
            if let address = await resolve(name), isTailscaleIP(address) { return address }
        }
        return nil
    }

    /// The first IPv4 address `name` resolves to. Gives up after a few seconds.
    private static func resolve(_ name: String) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask { await Task.detached(priority: .utility) { lookup(name) }.value }
            group.addTask {
                try? await Task.sleep(for: .seconds(3))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func lookup(_ name: String) -> String? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(name, nil, &hints, &result) == 0, let first = result else { return nil }
        defer { freeaddrinfo(result) }
        for entry in sequence(first: first, next: { $0.pointee.ai_next }) {
            guard let address = entry.pointee.ai_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            if let text = string(ip) { return text }
        }
        return nil
    }

    private static func string(_ address: in_addr) -> String? {
        var address = address
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &address, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: buffer)
    }
}
