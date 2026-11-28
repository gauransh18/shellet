import SwiftUI

/// One saved machine as a telemetry cell: unit ID and link state on top, the glyph,
/// the name set heavy, then address and round-trip time as labelled readouts.
/// Cells sit edge to edge in a grid separated by 1px rules.
struct MachineTile: View {
    let machine: Machine
    let unit: String
    let status: MachineStore.Status
    let isConnecting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(unit).telemetry(.caption2, weight: .semibold)
                    .foregroundStyle(Theme.dim)
                Spacer(minLength: 4)
                LinkState(status: status, isConnecting: isConnecting)
            }

            Image(systemName: machine.symbolName)
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(status == .offline ? Theme.faint : Theme.phosphor)
                .frame(height: 34, alignment: .leading)
                .padding(.top, 16)
                .accessibilityHidden(true)

            Spacer(minLength: 12)

            Text(machine.name).macro(17)
                .foregroundStyle(status == .offline ? Theme.dim : Theme.phosphor)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 2) {
                readout("ADDR", machine.displayAddress)
                readout("RTT", latency, highlight: isOffline)
            }
            .padding(.top, 8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .leading)
        .overlay {
            if isConnecting {
                Rectangle().strokeBorder(Theme.phosphor, lineWidth: 2)
            }
        }
        .animation(Theme.snap, value: status)
        .animation(Theme.snap, value: isConnecting)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(machine.name), \(accessibilityStatus)")
        .accessibilityHint("Connects to this computer")
    }

    private var isOffline: Bool { status == .offline }

    private var latency: String {
        switch status {
        case .online(let ms): "\(Int(ms.rounded())) MS"
        case .unknown: "---"
        case .offline: "NO REPLY"
        }
    }

    private var accessibilityStatus: String {
        switch status {
        case .online(let ms): "online, \(Int(ms.rounded())) milliseconds"
        case .unknown: "checking"
        case .offline: "offline"
        }
    }

    private func readout(_ label: String, _ value: String, highlight: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(label).telemetry(.caption2)
                .foregroundStyle(Theme.faint)
                .frame(width: 34, alignment: .leading)
            Text(value).telemetry(.caption2)
                .foregroundStyle(highlight ? Theme.hazard : Theme.phosphor)
                .lineLimit(1)
                .truncationMode(.middle)
                .contentTransition(.numericText())
        }
    }
}

/// ● ONLINE in terminal green (the only green in the app), ■ OFFLINE in hazard red,
/// a blinking cursor while probing or connecting.
private struct LinkState: View {
    let status: MachineStore.Status
    let isConnecting: Bool

    var body: some View {
        HStack(spacing: 5) {
            if isConnecting {
                BlinkCursor()
                Text("LINK").telemetry(.caption2, weight: .bold).foregroundStyle(Theme.phosphor)
            } else {
                switch status {
                case .online:
                    Rectangle().fill(Theme.terminalGreen).frame(width: 6, height: 6)
                    Text("ONLINE").telemetry(.caption2, weight: .bold).foregroundStyle(Theme.terminalGreen)
                case .offline:
                    Rectangle().strokeBorder(Theme.hazard, lineWidth: 1).frame(width: 6, height: 6)
                    Text("OFFLINE").telemetry(.caption2, weight: .bold).foregroundStyle(Theme.hazard)
                case .unknown:
                    BlinkCursor(color: Theme.dim)
                    Text("PROBE").telemetry(.caption2, weight: .bold).foregroundStyle(Theme.dim)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Holds the ADD button's place until the address resolves.
private struct ResolvingTag: View {
    var body: some View {
        HStack(spacing: 5) {
            BlinkCursor(color: Theme.dim)
            Text("RESOLV").telemetry(.caption2).foregroundStyle(Theme.dim)
        }
        .frame(minWidth: 72, minHeight: 30)
        .compartment(Theme.rule)
        .accessibilityLabel("Finding address")
    }
}

/// A computer found on the network that isn't saved yet: one row of the
/// discovery table.
struct NearbyRow: View {
    let service: BonjourBrowser.Service
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: Machine.symbolName(kind: service.kind, model: service.model))
                .font(.system(size: 18))
                .foregroundStyle(Theme.phosphor)
                .frame(width: 38, height: 38)
                .compartment(Theme.ruleStrong)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(service.name).macro(15)
                    .foregroundStyle(Theme.phosphor)
                    .lineLimit(1)
                Text(subtitle).telemetry(.caption2)
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if service.isResolved {
                Button(action: onAdd) {
                    Text("+ ADD")
                }
                .buttonStyle(OutlineButtonStyle())
                .accessibilityLabel("Add \(service.name)")
            } else {
                ResolvingTag()
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 12)
    }

    private var subtitle: String {
        let kind = Machine.friendlyModel(kind: service.kind, model: service.model)
        guard let host = service.host else { return "\(kind) // resolving" }
        let shortHost = host.hasSuffix(".local") ? String(host.dropLast(6)) : host
        return "\(kind) // \(shortHost)"
    }
}
