import SwiftUI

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
private struct VentGrille: View {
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
private struct ScanBeam: View {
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

    private var animates: Bool { !reduceMotion && status != .offline }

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
private struct AddPlaceholder: View {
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
