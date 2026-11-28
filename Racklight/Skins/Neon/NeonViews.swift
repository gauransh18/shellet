import SwiftUI

// Views for the "Night Rack" skin, moved here from the single-look app.
extension Neon {
    /// One saved machine as a rack bay: status LED and latency across the top, the
    /// machine's glyph lit in its own colour, then its name and address.
    struct MachineTile: View {
        let machine: Machine
        let status: MachineStore.Status
        let isConnecting: Bool

        private var accent: Color { Theme.accent(for: machine.name) }

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    StatusLight(status: status)
                    Text(statusText)
                        .font(.system(.caption, design: .monospaced).weight(.medium))
                        .foregroundStyle(isOnline ? Theme.led : Theme.tertiaryText)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                    Spacer(minLength: 4)
                    VentGrille()
                }

                Spacer(minLength: 16)

                Image(systemName: machine.symbolName)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(LinearGradient(colors: [accent, accent.opacity(0.65)],
                                                    startPoint: .top, endPoint: .bottom))
                    .glow(accent, radius: 12, active: isOnline)
                    .saturation(isOffline ? 0 : 1)
                    .opacity(isOffline ? 0.45 : 1)
                    .symbolEffect(.bounce, value: isConnecting)
                    .frame(height: 40, alignment: .leading)

                Spacer(minLength: 12)

                Text(machine.name)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(machine.displayAddress)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
                    .padding(.top, 3)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 168, alignment: .leading)
            .bay(tint: accent, tintStrength: isOnline ? 0.24 : 0.06)
            .overlay {
                if isConnecting { ScanBeam(color: accent) }
            }
            .animation(Theme.settle, value: status)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(machine.name), \(statusText)")
            .accessibilityHint("Connects to this computer")
        }

        private var isOffline: Bool { status == .offline }
        private var isOnline: Bool {
            if case .online = status { return true }
            return false
        }

        private var statusText: String {
            switch status {
            case .unknown: "checking"
            case .online(let ms): "\(Int(ms.rounded())) ms"
            case .offline: "offline"
            }
        }
    }

    /// Three short slots in the corner, like the vents on a rack unit.
    struct VentGrille: View {
        var body: some View {
            VStack(alignment: .trailing, spacing: 2.5) {
                ForEach(0..<3) { _ in
                    Capsule().fill(.white.opacity(0.10)).frame(width: 14, height: 2)
                }
            }
            .accessibilityHidden(true)
        }
    }

    /// A band of light that sweeps across the card while it connects.
    struct ScanBeam: View {
        let color: Color

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var sweep = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            GeometryReader { proxy in
                ZStack {
                    shape.fill(.black.opacity(0.35))
                    if !reduceMotion {
                        LinearGradient(colors: [.clear, color.opacity(0.55), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: proxy.size.width * 0.6)
                            .offset(x: sweep ? proxy.size.width : -proxy.size.width)
                    }
                    shape.strokeBorder(color.opacity(0.8), lineWidth: 1.5)
                        .glow(color, radius: 8)
                }
                .clipShape(shape)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: false)) { sweep = true }
            }
            .transition(.opacity)
            .allowsHitTesting(false)
        }
    }

    /// The rack light: green and breathing when the machine answers, dark when it doesn't.
    struct StatusLight: View {
        let status: MachineStore.Status

        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            Group {
                if animates {
                    // No trigger: the phase animator loops for as long as it's on screen.
                    bulb.phaseAnimator([false, true]) { light, bright in
                        lit(light, bright: bright)
                    } animation: { _ in .easeInOut(duration: 1.2) }
                } else {
                    lit(bulb, bright: true)
                }
            }
            .animation(Theme.settle, value: status)
            .accessibilityHidden(true)
        }

        private var bulb: some View {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .overlay(Circle().fill(.white.opacity(isOnline ? 0.5 : 0)).frame(width: 3, height: 3).offset(x: -1, y: -1))
        }

        private func lit(_ light: some View, bright: Bool) -> some View {
            light
                .shadow(color: isOnline ? Theme.led.opacity(bright ? 0.95 : 0.45) : .clear,
                        radius: bright ? 6 : 2.5)
                .opacity(status == .unknown && !bright ? 0.35 : 1)
        }

        // Only "checking" pulses: it is progress. An online light breathing forever is motion nobody caused.
        private var animates: Bool { !reduceMotion && status == .unknown }

        private var isOnline: Bool {
            if case .online = status { return true }
            return false
        }

        private var color: Color {
            switch status {
            case .online: Theme.led
            case .offline: Theme.ledDim
            case .unknown: Theme.amber
            }
        }
    }

    /// Holds the Add button's place, gently pulsing, until the address resolves.
    struct AddPlaceholder: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let capsule = Capsule().fill(Theme.panelRaised).frame(width: 68, height: 32)
            Group {
                if reduceMotion {
                    capsule
                } else {
                    capsule.phaseAnimator([0.5, 1.0]) { view, opacity in
                        view.opacity(opacity)
                    } animation: { _ in .easeInOut(duration: 0.9) }
                }
            }
            .accessibilityLabel("Finding address")
        }
    }

    /// A computer found on the network that isn't saved yet.
    struct NearbyRow: View {
        let service: BonjourBrowser.Service
        let onAdd: () -> Void

        private var accent: Color { Theme.accent(for: service.name) }

        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: Machine.symbolName(kind: service.kind, model: service.model))
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(accent)
                    .frame(width: 42, height: 42)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(accent.opacity(0.3), lineWidth: 1)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(service.name)
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if service.isResolved {
                    Button(action: onAdd) {
                        Label("Add", systemImage: "plus")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(TintedButtonStyle())
                    .hoverEffect(.highlight)
                    .accessibilityLabel("Add \(service.name)")
                    .transition(.scale.combined(with: .opacity))
                } else {
                    AddPlaceholder()
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .animation(Theme.settle, value: service.isResolved)
        }

        private var subtitle: String {
            let kind = Machine.friendlyModel(kind: service.kind, model: service.model)
            guard let host = service.host else { return "\(kind) · finding address…" }
            let shortHost = host.hasSuffix(".local") ? String(host.dropLast(6)) : host
            return "\(kind) · \(shortHost)"
        }
    }

    // MARK: - Pieces

    /// Big rounded title, a strip of LEDs (one per computer), and a one-line summary.
    struct RackHeader: View {
        let machines: [Machine]
        let statuses: [UnitStatus]
        let nearbyIDs: [String]
        let isBrowsing: Bool
        let onAdd: () -> Void
        let onSettings: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    Text("Racklight")
                        .font(.system(size: 36, weight: .heavy, design: .rounded))
                        .tracking(-0.8)
                        .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.7)],
                                                        startPoint: .top, endPoint: .bottom))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: onSettings) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 40, height: 40)
                            .background(Theme.panelRaised, in: Circle())
                    }
                    .buttonStyle(PressableStyle(size: .regular))
                    .hoverEffect(.lift)
                    .accessibilityLabel("Appearance")
                    Button(action: onAdd) {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 40, height: 40)
                            .background(Theme.led, in: Circle())
                            .glow(Theme.led, radius: 8)
                    }
                    .buttonStyle(PressableStyle(size: .regular))
                    .hoverEffect(.lift)
                    .accessibilityLabel("Add computer")
                }

                LEDStrip(statuses: statuses, nearbyIDs: nearbyIDs, isBrowsing: isBrowsing)

                Text(summary)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Theme.secondaryText)
                    .contentTransition(.numericText())
            }
            .padding(.top, 8)
        }

        private var onlineCount: Int {
            statuses.filter { if case .online = $0.status { true } else { false } }.count
        }

        private var summary: String {
            var parts: [String] = []
            if !machines.isEmpty { parts.append("\(onlineCount)/\(machines.count) online") }
            if nearbyIDs.count > 0 { parts.append("\(nearbyIDs.count) nearby") }
            if parts.isEmpty { parts.append(isBrowsing ? "scanning the network" : "no computers yet") }
            return parts.joined(separator: "  ·  ")
        }
    }

    /// The front of the rack: a green light per online computer, dark for offline, blue
    /// for ones found nearby. With nothing to show, one light chases along the strip.
    struct LEDStrip: View {
        let statuses: [UnitStatus]
        let nearbyIDs: [String]
        let isBrowsing: Bool

        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private let slots = 14

        var body: some View {
            HStack(spacing: 5) {
                if statuses.isEmpty && nearbyIDs.isEmpty {
                    if reduceMotion || !isBrowsing {
                        ForEach(0..<slots, id: \.self) { _ in led(Theme.ledDim.opacity(0.5), lit: false) }
                    } else {
                        TimelineView(.periodic(from: .now, by: 0.12)) { context in
                            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.12) % slots
                            HStack(spacing: 5) {
                                ForEach(0..<slots, id: \.self) { index in
                                    led(index == step ? Theme.led : Theme.ledDim.opacity(0.5), lit: index == step)
                                }
                            }
                        }
                    }
                } else {
                    ForEach(statuses) { unit in
                        switch unit.status {
                        case .online: led(Theme.led, lit: true)
                        case .offline: led(Theme.ledDim, lit: false)
                        case .unknown: led(Theme.amber.opacity(0.6), lit: false)
                        }
                    }
                    // Found but not added: an unlit green outline.
                    ForEach(nearbyIDs, id: \.self) { _ in
                        Capsule().strokeBorder(Theme.led.opacity(0.7), lineWidth: 1).frame(width: 14, height: 5)
                    }
                    ForEach(0..<max(0, slots - statuses.count - nearbyIDs.count), id: \.self) { _ in
                        led(Theme.ledDim.opacity(0.35), lit: false)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.45), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.edge, lineWidth: 1))
            .animation(Theme.settle, value: statuses)
            .animation(Theme.settle, value: nearbyIDs)
            .accessibilityHidden(true)
        }

        private func led(_ color: Color, lit: Bool) -> some View {
            Capsule()
                .fill(color)
                .frame(width: 14, height: 5)
                .glow(color, radius: 4, active: lit)
        }
    }

    struct ErrorBanner: View {
        let message: String
        let onDismiss: () -> Void

        var body: some View {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.alert)
                    .glow(Theme.alert, radius: 6)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 28, height: 28)
                        .background(Theme.panelRaised, in: Circle())
                }
                .accessibilityLabel("Dismiss")
            }
            .padding(14)
            .bay(cornerRadius: 18, tint: Theme.alert, tintStrength: 0.25)
        }
    }

    struct EmptyMachines: View {
        let onAdd: () -> Void

        var body: some View {
            VStack(spacing: 16) {
                RadarScope(size: 170)
                    .padding(.bottom, 6)
                Text("Scanning for computers")
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                // Non-breaking spaces keep the settings path on one line.
                Text("Turn on Screen Sharing on a Mac and it shows up here. It's in System\u{00A0}Settings\u{00A0}›\u{00A0}General\u{00A0}›\u{00A0}Sharing.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                Button(action: onAdd) {
                    Label("Add by address", systemImage: "plus")
                }
                .buttonStyle(LEDButtonStyle())
                .hoverEffect(.lift)
                .padding(.top, 4)
                Text("For Linux or a Raspberry Pi, add it by address.")
                    .font(.footnote)
                    .foregroundStyle(Theme.tertiaryText)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
    }


    // MARK: - Editor

    /// The machine's glyph in its own colour, lit up at the top of the sheet. The colour
    /// follows the name as you type it.
    struct EditorHero: View {
        let machine: Machine

        private var seed: String { machine.name.isEmpty ? machine.host : machine.name }
        private var accent: Color { seed.isEmpty ? Theme.led : Theme.accent(for: seed) }

        var body: some View {
            VStack(spacing: 10) {
                Image(systemName: machine.symbolName)
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(accent)
                    .glow(accent, radius: 16)
                    .frame(width: 92, height: 92)
                    .bay(cornerRadius: 26, tint: accent, tintStrength: 0.3)
                    .contentTransition(.symbolEffect(.replace))
                Text(seed.isEmpty ? "New computer" : seed)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .animation(Theme.settle, value: seed)
            .accessibilityHidden(true)
        }
    }


    // MARK: - Remote

    /// Shown over the black screen until the first frame arrives. The radar is the only
    /// looping animation in the remote view, and it's gone once connected.
    struct ConnectingCard: View {
        let name: String
        let onCancel: () -> Void

        var body: some View {
            VStack(spacing: 14) {
                RadarPulse(size: 54)
                VStack(spacing: 4) {
                    // Lowercase mono, the same voice as the tiles' "offline" and "12 ms".
                    Text("connecting…")
                        .font(.system(.caption, design: .monospaced).weight(.medium))
                        .foregroundStyle(Theme.led)
                    Text(name)
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                Button("Cancel", action: onCancel)
                    .buttonStyle(KeycapStyle(tint: Theme.secondaryText))
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .bay(cornerRadius: 26, tint: Theme.led, tintStrength: 0.2)
        }
    }

}
