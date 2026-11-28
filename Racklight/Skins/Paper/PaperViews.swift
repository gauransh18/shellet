import SwiftUI

// Views for the "Paper" skin, moved here from the single-look app.
extension Paper {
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
    struct AddPlaceholder: View {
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

    // MARK: - Pieces

    /// Serif title, a row of status marks (one per computer), and a one-line summary,
    /// closed off with a hairline like the top of a document.
    struct RackHeader: View {
        let machines: [Machine]
        let statuses: [UnitStatus]
        let nearbyIDs: [String]
        let isBrowsing: Bool
        let onAdd: () -> Void
        let onSettings: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    Text("Racklight")
                        .font(.system(size: 40, weight: .semibold, design: .serif))
                        .tracking(-1.2)
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button(action: onSettings) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .medium))
                            .frame(height: 19)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .hoverEffect(.highlight)
                    .accessibilityLabel("Appearance")
                    Button(action: onAdd) {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .hoverEffect(.highlight)
                    .accessibilityLabel("Add computer")
                }

                HStack(spacing: 12) {
                    StatusMarks(statuses: statuses, nearbyIDs: nearbyIDs, isBrowsing: isBrowsing)
                    Text(summary)
                        .font(.meta(.footnote))
                        .foregroundStyle(Theme.muted)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Rectangle().fill(Theme.border).frame(height: 1).padding(.top, 6)
            }
            .padding(.top, 12)
        }

        private var onlineCount: Int {
            statuses.filter { if case .online = $0.status { true } else { false } }.count
        }

        private var summary: String {
            var parts: [String] = []
            if !machines.isEmpty { parts.append("\(onlineCount) of \(machines.count) online") }
            if nearbyIDs.count > 0 { parts.append("\(nearbyIDs.count) nearby") }
            if parts.isEmpty { parts.append(isBrowsing ? "scanning the network" : "no computers yet") }
            return parts.joined(separator: " · ")
        }
    }

    /// One small mark per computer: filled green when online, grey when offline, an
    /// outline for ones found nearby. With nothing to show, one mark steps along.
    struct StatusMarks: View {
        let statuses: [UnitStatus]
        let nearbyIDs: [String]
        let isBrowsing: Bool

        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private let idleSlots = 6

        var body: some View {
            HStack(spacing: 3) {
                if statuses.isEmpty && nearbyIDs.isEmpty {
                    if reduceMotion || !isBrowsing {
                        ForEach(0..<idleSlots, id: \.self) { _ in mark(Theme.border) }
                    } else {
                        TimelineView(.periodic(from: .now, by: 0.25)) { context in
                            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.25) % idleSlots
                            HStack(spacing: 3) {
                                ForEach(0..<idleSlots, id: \.self) { index in
                                    mark(index == step ? Theme.ink : Theme.border)
                                }
                            }
                        }
                    }
                } else {
                    ForEach(statuses) { unit in
                        switch unit.status {
                        case .online: mark(Theme.green.text)
                        case .offline: mark(Theme.borderStrong)
                        case .unknown: mark(Theme.yellow.text.opacity(0.5))
                        }
                    }
                    ForEach(nearbyIDs, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 1.5).strokeBorder(Theme.muted, lineWidth: 1)
                            .frame(width: 6, height: 12)
                    }
                }
            }
            .animation(Theme.settle, value: statuses)
            .animation(Theme.settle, value: nearbyIDs)
            .accessibilityHidden(true)
        }

        private func mark(_ color: Color) -> some View {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 6, height: 12)
        }
    }

    struct ErrorBanner: View {
        let message: String
        let onDismiss: () -> Void

        var body: some View {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.red.text)
                Text(message)
                    .font(.subheadline)
                    .lineSpacing(3)
                    .foregroundStyle(Theme.red.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.red.text.opacity(0.7))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Dismiss")
            }
            .padding(14)
            .background(Theme.red.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    struct EmptyMachines: View {
        let onAdd: () -> Void

        var body: some View {
            VStack(spacing: 18) {
                RadarScope(size: 160)
                    .padding(.bottom, 8)
                Text("Looking for computers")
                    .font(.editorial(.title2))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.ink)
                // Non-breaking spaces keep the settings path on one line.
                Text("Turn on Screen Sharing on a Mac and it shows up here. It's in System\u{00A0}Settings\u{00A0}›\u{00A0}General\u{00A0}›\u{00A0}Sharing.")
                    .font(.subheadline)
                    .lineSpacing(4)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                Button(action: onAdd) {
                    Label("Add by address", systemImage: "plus")
                }
                .buttonStyle(PrimaryButtonStyle())
                .hoverEffect(.highlight)
                .padding(.top, 4)
                Text("For Linux or a Raspberry Pi, add it by address.")
                    .font(.footnote)
                    .foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
            .frame(maxWidth: .infinity)
        }
    }


    // MARK: - Editor

    /// The machine's glyph on its pale tint at the top of the sheet. The tint follows
    /// the name as you type it.
    struct EditorHero: View {
        let machine: Machine

        private var seed: String { machine.name.isEmpty ? machine.host : machine.name }
        private var tint: Theme.Pastel { seed.isEmpty ? Theme.neutral : Theme.pastel(for: seed) }

        var body: some View {
            VStack(spacing: 12) {
                GlyphTile(symbol: machine.symbolName, tint: tint, size: 72)
                Text(seed.isEmpty ? "New computer" : seed)
                    .font(.editorial(.title3))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .animation(Theme.settle, value: seed)
            .accessibilityHidden(true)
        }
    }


    // MARK: - Remote

    /// Shown until the first frame arrives. The pulse is the only looping animation in
    /// the remote view, and it's gone once connected.
    struct ConnectingCard: View {
        let name: String
        let onCancel: () -> Void

        var body: some View {
            VStack(spacing: 14) {
                PulseDot(size: 36)
                VStack(spacing: 4) {
                    Text("connecting…")
                        .font(.meta(.caption))
                        .foregroundStyle(Theme.muted)
                    Text(name)
                        .font(.editorial(.title3))
                        .tracking(-0.3)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
                Button("Cancel", action: onCancel)
                    .buttonStyle(KeyStyle(tint: Theme.muted))
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
            .card()
        }
    }

}
