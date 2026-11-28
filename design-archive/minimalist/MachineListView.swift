import SwiftUI

/// Home screen: saved machines as tiles with live status, and computers found nearby.
struct MachineListView: View {
    let session: VNCSession
    let store: MachineStore
    let browser: BonjourBrowser

    @State private var editor: EditorRequest?
    @State private var connectingID: Machine.ID?

    @State private var tilesShown = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Two or more tiles across; one across at accessibility text sizes so names and
    /// status don't truncate.
    private var columns: [GridItem] {
        if typeSize.isAccessibilitySize { return [GridItem(.flexible())] }
        // Bigger bays on iPad so a row of four doesn't look like thumbnails.
        let minimum: CGFloat = sizeClass == .regular ? 210 : 158
        return [GridItem(.adaptive(minimum: minimum), spacing: 12)]
    }

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                RackHeader(machines: store.machines,
                           statuses: store.machines.map { store.status(for: $0) },
                           nearbyCount: nearby.count,
                           isBrowsing: browser.isBrowsing,
                           onAdd: addManually)

                if let message = session.lastError {
                    ErrorBanner(message: message) { session.dismissError() }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if store.machines.isEmpty && nearby.isEmpty {
                    EmptyMachines { addManually() }
                        .transition(.opacity)
                }

                if !store.machines.isEmpty {
                    section("Your computers", count: store.machines.count) {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(Array(store.machines.enumerated()), id: \.element.id) { index, machine in
                                Button {
                                    Task { await connect(machine) }
                                } label: {
                                    MachineTile(machine: machine,
                                                status: store.status(for: machine),
                                                isConnecting: connectingID == machine.id)
                                }
                                .buttonStyle(PressableStyle())
                                .hoverEffect(.highlight)
                                .contextMenu { menu(for: machine) }
                                .transition(.opacity)
                                // Tiles cascade in on first appearance instead of popping in together.
                                .opacity(tilesShown || reduceMotion ? 1 : 0)
                                .offset(y: tilesShown || reduceMotion ? 0 : 12)
                                .animation(Theme.reveal.delay(Double(min(index, 8)) * 0.08), value: tilesShown)
                            }
                        }
                    }
                }

                if !nearby.isEmpty {
                    section("Nearby", count: nearby.count, scanning: browser.isBrowsing) {
                        VStack(spacing: 0) {
                            ForEach(Array(nearby.enumerated()), id: \.element.id) { index, service in
                                if index > 0 { Rectangle().fill(Theme.border).frame(height: 1).padding(.leading, 64) }
                                NearbyRow(service: service) { add(service) }
                                    .transition(.move(edge: .leading).combined(with: .opacity))
                            }
                        }
                        .card()
                    }
                    .transition(.opacity)
                }

                if let failure = browser.failure {
                    Label(failure, systemImage: "wifi.exclamationmark")
                        .font(.footnote)
                        .foregroundStyle(Theme.yellow.text)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 56)
            // Keeps rows and the grid readable on iPad instead of running edge to edge.
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
            .animation(Theme.settle, value: store.machines.map(\.id))
            .animation(Theme.settle, value: nearby.map(\.id))
            .animation(Theme.settle, value: session.lastError)
        }
        .scrollIndicators(.hidden)
        .background { PaperBackdrop() }
        .refreshable { await store.checkAll() }
        .sensoryFeedback(.impact(weight: .medium), trigger: connectingID) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: editor?.id) { _, new in new != nil }
        .sheet(item: $editor) { request in
            MachineEditor(request: request,
                          hasSavedPassword: CredentialVault.hasPassword(for: request.machine.id)) { machine, password, remember, connectNow in
                saveFromEditor(request: request, machine: machine, password: password,
                               remember: remember, connectNow: connectNow)
            }
        }
        .task {
            tilesShown = true
            browser.start()
            store.startMonitoring()
            applyLaunchArguments()
        }
        .onDisappear {
            store.stopMonitoring()
            connectingID = nil
        }
        // A refused connection can fail before the remote screen ever shows, so this
        // view never disappears; clear the card's connecting state here too.
        .onChange(of: session.phase) { _, phase in
            switch phase {
            case .idle, .disconnected: connectingID = nil
            case .connecting, .connected: break
            }
        }
    }

    // MARK: Sections

    private func section<Content: View>(_ title: String, count: Int, scanning: Bool = false,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.editorial(.title2))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.ink)
                Text("\(count)")
                    .font(.meta(.subheadline))
                    .foregroundStyle(Theme.faint)
                    .contentTransition(.numericText())
                Spacer()
                if scanning {
                    HStack(spacing: 6) {
                        PulseDot(size: 12)
                        Text("scanning").font(.meta(.caption)).foregroundStyle(Theme.muted)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    @ViewBuilder
    private func menu(for machine: Machine) -> some View {
        Button {
            Task { await connect(machine) }
        } label: {
            Label("Connect", systemImage: "play.display")
        }
        Button {
            editor = EditorRequest(mode: .edit, machine: machine)
        } label: {
            Label("Edit", systemImage: "pencil")
        }
        Button(role: .destructive) {
            store.delete(machine)
        } label: {
            Label("Remove", systemImage: "trash")
        }
    }

    /// Discovered computers that aren't saved yet.
    private var nearby: [BonjourBrowser.Service] {
        browser.services.filter { service in
            !store.machines.contains { $0.bonjourName == service.name || ($0.host == service.host && $0.port == service.port) }
        }
    }

    // MARK: Actions

    private func addManually() {
        editor = EditorRequest(mode: .add, machine: Machine(name: "", host: ""))
    }

    private func add(_ service: BonjourBrowser.Service) {
        let machine = Machine(name: service.name,
                              host: service.host ?? "",
                              port: service.port ?? 5900,
                              kind: service.kind,
                              model: service.model,
                              bonjourName: service.name)
        editor = EditorRequest(mode: .add, machine: machine)
    }

    private func saveFromEditor(request: EditorRequest, machine: Machine, password: String,
                                remember: Bool, connectNow: Bool) {
        switch request.mode {
        case .add, .edit:
            store.save(machine, password: password, rememberPassword: remember)
            if connectNow {
                start(machine, password: password.isEmpty ? nil : password)
            }
        case .signIn:
            store.save(machine, password: password, rememberPassword: remember)
            start(machine, password: password)
        }
    }

    private func connect(_ machine: Machine) async {
        guard connectingID == nil else { return }
        session.dismissError()
        if CredentialVault.hasPassword(for: machine.id) {
            guard let password = await CredentialVault.password(for: machine.id, machineName: machine.name) else {
                return // Face ID cancelled
            }
            start(machine, password: password)
        } else {
            editor = EditorRequest(mode: .signIn, machine: machine)
        }
    }

    private func start(_ machine: Machine, password: String?) {
        var target = machine
        // Prefer the address Bonjour just found, in case DHCP gave the machine a new one.
        if let name = machine.bonjourName,
           let live = browser.services.first(where: { $0.name == name && $0.isResolved }) {
            target.host = live.host ?? target.host
            target.port = live.port ?? target.port
        }
        connectingID = machine.id
        session.connect(ConnectionConfig(host: target.host,
                                         port: target.port,
                                         username: target.username,
                                         password: password ?? "",
                                         displayName: machine.name,
                                         machineID: machine.id))
    }

    /// Spike testing only: `-rlHost 127.0.0.1 -rlPort 5901 -rlPassword … -rlAutoConnect YES`.
    private func applyLaunchArguments() {
        #if DEBUG
        let defaults = UserDefaults.standard
        guard let host = defaults.string(forKey: "rlHost"), defaults.bool(forKey: "rlAutoConnect") else { return }
        if let path = defaults.string(forKey: "rlRenderPath").flatMap(FrameRenderer.Path.init(rawValue:)) {
            session.renderPath = path
        }
        let port = defaults.integer(forKey: "rlPort")
        session.connect(ConnectionConfig(host: host,
                                         port: UInt16(clamping: port > 0 ? port : 5900),
                                         username: defaults.string(forKey: "rlUsername") ?? "",
                                         password: defaults.string(forKey: "rlPassword") ?? "",
                                         displayName: host))
        #endif
    }
}

// MARK: - Pieces

/// Serif title, a row of status marks (one per computer), and a one-line summary,
/// closed off with a hairline like the top of a document.
private struct RackHeader: View {
    let machines: [Machine]
    let statuses: [MachineStore.Status]
    let nearbyCount: Int
    let isBrowsing: Bool
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Text("Racklight")
                    .font(.system(size: 40, weight: .semibold, design: .serif))
                    .tracking(-1.2)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                }
                .buttonStyle(PrimaryButtonStyle())
                .hoverEffect(.highlight)
                .accessibilityLabel("Add computer")
            }

            HStack(spacing: 12) {
                StatusMarks(statuses: statuses, nearbyCount: nearbyCount, isBrowsing: isBrowsing)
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
        statuses.filter { if case .online = $0 { true } else { false } }.count
    }

    private var summary: String {
        var parts: [String] = []
        if !machines.isEmpty { parts.append("\(onlineCount) of \(machines.count) online") }
        if nearbyCount > 0 { parts.append("\(nearbyCount) nearby") }
        if parts.isEmpty { parts.append(isBrowsing ? "scanning the network" : "no computers yet") }
        return parts.joined(separator: " · ")
    }
}

/// One small mark per computer: filled green when online, grey when offline, an
/// outline for ones found nearby. With nothing to show, one mark steps along.
private struct StatusMarks: View {
    let statuses: [MachineStore.Status]
    let nearbyCount: Int
    let isBrowsing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let idleSlots = 6

    var body: some View {
        HStack(spacing: 3) {
            if statuses.isEmpty && nearbyCount == 0 {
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
                ForEach(Array(statuses.enumerated()), id: \.offset) { _, status in
                    switch status {
                    case .online: mark(Theme.green.text)
                    case .offline: mark(Theme.borderStrong)
                    case .unknown: mark(Theme.yellow.text.opacity(0.5))
                    }
                }
                ForEach(0..<nearbyCount, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1.5).strokeBorder(Theme.muted, lineWidth: 1)
                        .frame(width: 6, height: 12)
                }
            }
        }
        .animation(Theme.settle, value: statuses)
        .animation(Theme.settle, value: nearbyCount)
        .accessibilityHidden(true)
    }

    private func mark(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 6, height: 12)
    }
}

private struct ErrorBanner: View {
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

private struct EmptyMachines: View {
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
