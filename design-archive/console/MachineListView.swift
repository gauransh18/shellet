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
        return [GridItem(.adaptive(minimum: minimum), spacing: 0)]
    }

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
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
                    VStack(alignment: .leading, spacing: 10) {
                        ZoneLabel(label: "Units", readout: String(format: "%02d registered", store.machines.count))
                        // Spacing 0 and a centred 1px stroke per cell: neighbours share one rule.
                        LazyVGrid(columns: columns, spacing: 0) {
                            ForEach(Array(store.machines.enumerated()), id: \.element.id) { index, machine in
                                Button {
                                    Task { await connect(machine) }
                                } label: {
                                    MachineTile(machine: machine,
                                                unit: Theme.unitID(index),
                                                status: store.status(for: machine),
                                                isConnecting: connectingID == machine.id)
                                }
                                .buttonStyle(CellPressStyle())
                                .overlay(Rectangle().stroke(Theme.rule, lineWidth: 1))
                                .hoverEffect(.highlight)
                                .contextMenu { menu(for: machine) }
                                .transition(.opacity)
                                // Cells come up one after another, like a system booting.
                                .opacity(tilesShown || reduceMotion ? 1 : 0)
                                .animation(Theme.reveal.delay(Double(min(index, 8)) * 0.07), value: tilesShown)
                            }
                        }
                        .padding(0.5)
                    }
                }

                if !nearby.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ZoneLabel(label: "Nearby // Bonjour",
                                  readout: browser.isBrowsing ? "scanning" : String(format: "%02d found", nearby.count))
                        VStack(spacing: 0) {
                            ForEach(Array(nearby.enumerated()), id: \.element.id) { index, service in
                                if index > 0 { Rule() }
                                NearbyRow(service: service) { add(service) }
                                    .transition(.opacity)
                            }
                        }
                        .compartment()
                    }
                    .transition(.opacity)
                }

                if let failure = browser.failure {
                    Label(failure, systemImage: "wifi.exclamationmark")
                        .font(.data(.caption2))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.hazard)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 48)
            // Keeps rows and the grid readable on iPad instead of running edge to edge.
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
            .animation(Theme.snap, value: store.machines.map(\.id))
            .animation(Theme.snap, value: nearby.map(\.id))
            .animation(Theme.snap, value: session.lastError)
        }
        .scrollIndicators(.hidden)
        .background { ScanlineBackdrop() }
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

/// Console masthead: the name set huge and tight, a hazard-red rule, then a strip of
/// readouts and a bar per unit.
private struct RackHeader: View {
    let machines: [Machine]
    let statuses: [MachineStore.Status]
    let nearbyCount: Int
    let isBrowsing: Bool
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Racklight").macro(46)
                        .foregroundStyle(Theme.phosphor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                    Text("Remote ops console // rev 0.1").telemetry(.caption2)
                        .foregroundStyle(Theme.dim)
                }
                Spacer(minLength: 12)
                Button(action: onAdd) { Text("+ Add") }
                    .buttonStyle(CommandButtonStyle())
                    .padding(.top, 8)
                    .accessibilityLabel("Add computer")
            }

            Rule(color: Theme.hazard, weight: 2)

            HStack(spacing: 0) {
                stat("Units", machines.count)
                Rectangle().fill(Theme.rule).frame(width: 1)
                stat("Online", onlineCount)
                Rectangle().fill(Theme.rule).frame(width: 1)
                stat("Nearby", nearbyCount)
                Rectangle().fill(Theme.rule).frame(width: 1)
                UnitBars(statuses: statuses, nearbyCount: nearbyCount, isBrowsing: isBrowsing)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 10)
            }
            .frame(height: 58)
            .compartment()
        }
        .padding(.top, 8)
    }

    private var onlineCount: Int {
        statuses.filter { if case .online = $0 { true } else { false } }.count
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
private struct UnitBars: View {
    let statuses: [MachineStore.Status]
    let nearbyCount: Int
    let isBrowsing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let idleSlots = 8

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            if statuses.isEmpty && nearbyCount == 0 {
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
                ForEach(Array(statuses.enumerated()), id: \.offset) { _, status in
                    switch status {
                    case .online: bar(Theme.phosphor, height: 1)
                    case .offline: bar(Theme.hazard, height: 0.3)
                    case .unknown: bar(Theme.dim, height: 0.6)
                    }
                }
                ForEach(0..<nearbyCount, id: \.self) { _ in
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

private struct ErrorBanner: View {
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
            // Sentence case on purpose: a whole paragraph in uppercase mono is hard to read.
            Text(message)
                .font(.footnote)
                .lineSpacing(2)
                .foregroundStyle(Theme.phosphor)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Theme.hazard.opacity(0.08))
        .compartment(Theme.hazard, width: 2)
    }
}

/// No units yet: a giant 00, the scanning reticle, and how to get a Mac to show up.
private struct EmptyMachines: View {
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
                Reticle(size: 120)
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
