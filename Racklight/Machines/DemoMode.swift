#if DEBUG
import Foundation

/// `-rlDemo YES` (Debug builds only): a made-up set of computers for screenshots and
/// promo clips. The saved list on the device is neither read nor changed, nothing is
/// discovered on the network, and every status is canned, so no real machine's name or
/// address can end up on screen.
enum DemoMode {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "rlDemo") }

    static let machines: [Machine] = entries.map(\.machine)

    static func status(for machine: Machine) -> MachineStore.Status {
        entries.first { $0.machine.id == machine.id }?.status ?? .offline
    }

    private static let entries: [(machine: Machine, status: MachineStore.Status)] = [
        (Machine(name: "Studio Mac mini", host: "studio.local", kind: .mac, model: "Mac16,10"), .online(latencyMs: 12)),
        (Machine(name: "Render Box", host: "render.local", kind: .mac, model: "Mac14,14"), .online(latencyMs: 18)),
        (Machine(name: "MacBook Air", host: "macbook-air.local", kind: .mac, model: "Mac15,12"), .offline),
        (Machine(name: "Pi-hole", host: "10.0.1.20", kind: .raspberryPi), .online(latencyMs: 9)),
    ]
}
#endif
