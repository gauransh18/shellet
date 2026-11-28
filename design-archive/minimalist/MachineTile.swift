import SwiftUI

/// One saved machine: its glyph on a pale tint, a status pill, then its name and
/// address in mono.
struct MachineTile: View {
    let machine: Machine
    let status: MachineStore.Status
    let isConnecting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                GlyphTile(symbol: machine.symbolName,
                          tint: Theme.pastel(for: machine.name),
                          dimmed: status == .offline)
                    .symbolEffect(.bounce, value: isConnecting)
                Spacer(minLength: 8)
                StatusBadge(text: badgeText, tint: badgeTint)
            }

            Spacer(minLength: 22)

            Text(machine.name)
                .font(.headline)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            // Address and latency on their own lines so neither truncates the other.
            VStack(alignment: .leading, spacing: 2) {
                Text(machine.displayAddress)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(latencyText)
                    .foregroundStyle(Theme.faint)
                    .contentTransition(.numericText())
            }
            .font(.meta(.caption2))
            .foregroundStyle(Theme.muted)
            .padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .card(border: isConnecting ? Theme.ink : Theme.border)
        .overlay {
            if isConnecting {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.surface.opacity(0.75))
                    .overlay {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).tint(Theme.ink)
                            Text("connecting…").font(.meta(.caption)).foregroundStyle(Theme.ink)
                        }
                    }
                    .transition(.opacity)
            }
        }
        .animation(Theme.settle, value: status)
        .animation(Theme.settle, value: isConnecting)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(machine.name), \(accessibilityStatus)")
        .accessibilityHint("Connects to this computer")
    }

    private var latencyText: String {
        switch status {
        case .online(let ms): "\(Int(ms.rounded())) ms"
        case .unknown: "–"
        case .offline: "no reply"
        }
    }

    private var badgeText: String {
        switch status {
        case .unknown: "Checking"
        case .online: "Online"
        case .offline: "Offline"
        }
    }

    private var badgeTint: Theme.Pastel {
        switch status {
        case .unknown: Theme.yellow
        case .online: Theme.green
        case .offline: Theme.neutral
        }
    }

    private var accessibilityStatus: String {
        if case .online(let ms) = status { return "online, \(Int(ms.rounded())) milliseconds" }
        return badgeText.lowercased()
    }
}

/// Holds the Add button's place, gently pulsing, until the address resolves.
private struct AddPlaceholder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Theme.surfaceSunken)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
            .frame(width: 62, height: 32)
        Group {
            if reduceMotion {
                shape
            } else {
                shape.phaseAnimator([0.45, 1.0]) { view, opacity in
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

    var body: some View {
        HStack(spacing: 12) {
            GlyphTile(symbol: Machine.symbolName(kind: service.kind, model: service.model),
                      tint: Theme.pastel(for: service.name),
                      size: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(service.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.meta(.caption))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if service.isResolved {
                Button(action: onAdd) {
                    Label("Add", systemImage: "plus")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(SecondaryButtonStyle())
                .hoverEffect(.highlight)
                .accessibilityLabel("Add \(service.name)")
                .transition(.opacity)
            } else {
                AddPlaceholder()
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .animation(Theme.settle, value: service.isResolved)
    }

    private var subtitle: String {
        let kind = Machine.friendlyModel(kind: service.kind, model: service.model)
        guard let host = service.host else { return "\(kind) · finding address…" }
        let shortHost = host.hasSuffix(".local") ? String(host.dropLast(6)) : host
        return "\(kind) · \(shortHost)"
    }
}
