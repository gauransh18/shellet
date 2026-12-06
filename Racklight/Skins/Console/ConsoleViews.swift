import SwiftUI

// Views for the "Console" skin, moved here from the single-look app.
extension Console {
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
    struct LinkState: View {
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
    struct ResolvingTag: View {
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

    // MARK: - Pieces

    /// Console masthead: the name set huge and tight, a hazard-red rule, then a strip of
    /// readouts and a bar per unit.
    struct RackHeader: View {
        let machines: [Machine]
        let statuses: [UnitStatus]
        let nearbyIDs: [String]
        let isBrowsing: Bool
        let onAdd: () -> Void
        let onSettings: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Mascot(pose: .hello, size: 54, arrives: false)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shellet").macro(46)
                            .foregroundStyle(Theme.phosphor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .accessibilityAddTraits(.isHeader)
                        Text("Remote ops console // rev 0.1").telemetry(.caption2)
                            .foregroundStyle(Theme.dim)
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 0) {
                        Button(action: onAdd) { Text("+ Add") }
                            .buttonStyle(CommandButtonStyle())
                            .accessibilityLabel("Add computer")
                        Button(action: onSettings) { Text("[ Cfg ]") }
                            .font(.data(.caption2, weight: .semibold))
                            .tracking(1)
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.dim)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                            .accessibilityLabel("Config")
                    }
                    .padding(.top, 8)
                }

                Rule(color: Theme.hazard, weight: 2)

                HStack(spacing: 0) {
                    stat("Units", machines.count)
                    Rectangle().fill(Theme.rule).frame(width: 1)
                    stat("Online", onlineCount)
                    Rectangle().fill(Theme.rule).frame(width: 1)
                    stat("Nearby", nearbyIDs.count)
                    Rectangle().fill(Theme.rule).frame(width: 1)
                    UnitBars(statuses: statuses, nearbyIDs: nearbyIDs, isBrowsing: isBrowsing)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 10)
                }
                .frame(height: 58)
                .compartment()
            }
            .padding(.top, 8)
        }

        private var onlineCount: Int {
            statuses.filter { if case .online = $0.status { true } else { false } }.count
        }

        private func stat(_ label: String, _ value: Int) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).telemetry(.caption2).foregroundStyle(Theme.faint)
                Text(String(format: "%02d", value)).macro(24)
                    .foregroundStyle(Theme.phosphor)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    /// One vertical bar per unit, like a barcode: full height when online, a short red
    /// stub when offline, an outline for each computer found nearby. With nothing to
    /// show, a single bar walks the strip while scanning.
    struct UnitBars: View {
        let statuses: [UnitStatus]
        let nearbyIDs: [String]
        let isBrowsing: Bool

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private let idleSlots = 8

        var body: some View {
            HStack(alignment: .bottom, spacing: 3) {
                if statuses.isEmpty && nearbyIDs.isEmpty {
                    if reduceMotion || !isBrowsing {
                        ForEach(0..<idleSlots, id: \.self) { _ in bar(Theme.rule, height: 1) }
                    } else {
                        TimelineView(.periodic(from: .now, by: 0.15)) { context in
                            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.15) % idleSlots
                            HStack(alignment: .bottom, spacing: 3) {
                                ForEach(0..<idleSlots, id: \.self) { index in
                                    bar(index == step ? Theme.hazard : Theme.rule, height: index == step ? 1 : 0.3)
                                }
                            }
                        }
                    }
                } else {
                    ForEach(statuses) { unit in
                        switch unit.status {
                        case .online: bar(Theme.phosphor, height: 1)
                        case .offline: bar(Theme.hazard, height: 0.3)
                        case .unknown: bar(Theme.dim, height: 0.6)
                        }
                    }
                    ForEach(nearbyIDs, id: \.self) { _ in
                        Rectangle().strokeBorder(Theme.dim, lineWidth: 1).frame(width: 5, height: 30)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(height: 30)
            .animation(Theme.snap, value: statuses)
            .accessibilityHidden(true)
        }

        private func bar(_ color: Color, height: CGFloat) -> some View {
            Rectangle().fill(color).frame(width: 5, height: 30 * height)
        }
    }

    struct ErrorBanner: View {
        let message: String
        let onDismiss: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("ERR // Link failed").telemetry(.caption, weight: .bold)
                        .foregroundStyle(Theme.hazard)
                    Spacer()
                    Button(action: onDismiss) { Text("[ X ]") }
                        .font(.data(.caption, weight: .bold))
                        .foregroundStyle(Theme.hazard)
                        .accessibilityLabel("Dismiss")
                }
                HStack(alignment: .top, spacing: 10) {
                    Mascot(pose: .worried, size: 40, arrives: false)
                    // Sentence case on purpose: a whole paragraph in uppercase mono is hard to read.
                    Text(message)
                        .font(.footnote)
                        .lineSpacing(2)
                        .foregroundStyle(Theme.phosphor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
            .background(Theme.hazard.opacity(0.08))
            .compartment(Theme.hazard, width: 2)
        }
    }

    /// No units yet: a giant 00, the scanning reticle, and how to get a Mac to show up.
    struct EmptyMachines: View {
        let onAdd: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    Text("00").macro(120)
                        .foregroundStyle(Theme.rule)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Units").telemetry(.caption, weight: .bold)
                        Text("registered").telemetry(.caption)
                    }
                    .foregroundStyle(Theme.dim)
                    .padding(.bottom, 16)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("No computers yet")

                HStack(alignment: .top, spacing: 16) {
                    Mascot(pose: .wave, size: 120)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            BlinkCursor(color: Theme.hazard)
                            Text("Scanning _rfb._tcp").telemetry(.caption2, weight: .bold)
                                .foregroundStyle(Theme.phosphor)
                        }
                        Text("Turn on Screen Sharing on a Mac and it shows up here. It's in System\u{00A0}Settings\u{00A0}›\u{00A0}General\u{00A0}›\u{00A0}Sharing.")
                            .font(.footnote)
                            .lineSpacing(2)
                            .foregroundStyle(Theme.dim)
                    }
                }

                Rule()

                HStack(alignment: .center) {
                    Text("Linux / Raspberry Pi:\nadd by address").telemetry(.caption2)
                        .foregroundStyle(Theme.faint)
                    Spacer()
                    Button(action: onAdd) { Text("+ Add by address") }
                        .buttonStyle(CommandButtonStyle())
                }
            }
            .padding(.top, 8)
        }
    }


    // MARK: - Editor

    /// The machine's glyph in a ruled square with corner marks, its name set heavy
    /// underneath.
    struct EditorHero: View {
        let machine: Machine

        private var seed: String { machine.name.isEmpty ? machine.host : machine.name }

        var body: some View {
            VStack(spacing: 12) {
                Image(systemName: machine.symbolName)
                    .font(.system(size: 30))
                    .foregroundStyle(Theme.phosphor)
                    .frame(width: 72, height: 72)
                    .compartment(Theme.ruleStrong)
                    .cornerMarks()
                    .contentTransition(.symbolEffect(.replace))
                Text(seed.isEmpty ? "New unit" : seed).macro(22)
                    .foregroundStyle(Theme.phosphor)
                    .lineLimit(1)
                Text(machine.kind.label + " // port \(machine.port)").telemetry(.caption2)
                    .foregroundStyle(Theme.dim)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .animation(Theme.snap, value: seed)
            .accessibilityHidden(true)
        }
    }


    // MARK: - Remote

    /// Shown until the first frame arrives. The blinking cursor is the only looping
    /// animation in the remote view, and it's gone once connected.
    struct ConnectingCard: View {
        let name: String
        let onCancel: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                MascotScuttle(size: 64)
                HStack(spacing: 6) {
                    BlinkCursor()
                    Text("Establishing link").telemetry(.caption2, weight: .bold)
                        .foregroundStyle(Theme.phosphor)
                }
                Text(name).macro(26)
                    .foregroundStyle(Theme.phosphor)
                    .lineLimit(2)
                Text("Waiting for its screen").telemetry(.caption2)
                    .foregroundStyle(Theme.dim)
                Rule()
                Button(action: onCancel) { Text("Abort") }
                    .buttonStyle(OutlineButtonStyle(tint: Theme.hazard))
            }
            .padding(16)
            .frame(width: 260, alignment: .leading)
            .background(Theme.background)
            .compartment(Theme.ruleStrong)
            .cornerMarks()
        }
    }

}
