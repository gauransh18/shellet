import SwiftUI

/// Home screen controller: saved machines, computers found nearby, and everything
/// that happens when you tap them. The look comes from the chosen skin, which only
/// lays out a `HomeModel`.
struct MachineListView: View {
    let session: VNCSession
    let store: MachineStore
    let browser: BonjourBrowser

    @Environment(\.skin) private var skin
    @State private var editor: EditorRequest?
    @State private var connectingID: Machine.ID?
    @State private var showingAppearance = false
    @State private var panelMachine: Machine?
    @State private var proRequest: ProRequest?
    @State private var terminalMachine: Machine?
    @Environment(ProStore.self) private var pro

    var body: some View {
        Group {
            switch skin {
            case .neon: Neon.Home(model: model).transition(.opacity)
            case .paper: Paper.Home(model: model).transition(.opacity)
            case .console: Console.Home(model: model).transition(.opacity)
            case .modular: Modular.Home(model: model).transition(.opacity)
            case .pop: Pop.Home(model: model).transition(.opacity)
            case .hello: Hello.Home(model: model).transition(.opacity)
            }
        }
        .refreshable { await store.checkAll() }
        .sensoryFeedback(.impact(weight: .medium), trigger: connectingID) { _, new in new != nil && Haptics.isEnabled }
        .sensoryFeedback(.selection, trigger: editor?.id) { _, new in new != nil && Haptics.isEnabled }
        .sheet(item: $editor) { request in
            MachineEditor(request: request,
                          hasSavedPassword: CredentialVault.hasPassword(for: request.machine.id)) { machine, password, remember, connectNow in
                saveFromEditor(request: request, machine: machine, password: password,
                               remember: remember, connectNow: connectNow)
            }
            // Signing in is a couple of fields: it can sit halfway, over the machines.
            .presentationDetents(request.mode == .signIn ? [.medium, .large] : [.large])
            .presentationDragIndicator(request.mode == .signIn ? .visible : .hidden)
            .presentationCornerRadius(skin.sheetCornerRadius)
        }
        .sheet(item: $panelMachine) { machine in
            // Controls dial the same address the status check found; the username
            // callback below still saves onto the stored machine.
            MachinePanel(machine: store.routed(machine),
                         status: store.status(for: machine),
                         connect: { openRemote(machine) },
                         onUsername: { name in
                             var updated = machine
                             updated.username = name
                             store.save(updated, password: nil, rememberPassword: true)
                         })
                .presentationCornerRadius(skin.sheetCornerRadius)
        }
        .proPaywall($proRequest)
        .fullScreenCover(item: $terminalMachine) { machine in
            TerminalScreen(machine: machine, host: store.routed(machine).host) { name in
                var updated = machine
                updated.username = name
                store.save(updated, password: nil, rememberPassword: true)
            }
        }
        .sheet(isPresented: $showingAppearance) {
            AppearanceSettings()
                .presentationCornerRadius(skin.sheetCornerRadius)
        }
        // The error banner is on screen; make sure VoiceOver hears it too.
        .onChange(of: session.lastError) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
        .task {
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
            case .connecting, .connected, .paused: break
            }
        }
    }

    private var model: HomeModel {
        HomeModel(machines: store.machines.map(store.marked),
                  status: { store.status(for: $0) },
                  nearby: nearby,
                  isBrowsing: browser.isBrowsing,
                  browseFailure: browser.failure,
                  lastError: session.lastError,
                  connectingID: connectingID,
                  open: { machine in Task { await connect(machine) } },
                  connect: { machine in Task { await connect(machine) } },
                  showControls: { machine in
                      Haptics.open()
                      panelMachine = machine
                  },
                  openTerminal: { machine in
                      Haptics.open()
                      terminalMachine = machine
                  },
                  edit: { editor = EditorRequest(mode: .edit, machine: $0) },
                  remove: { store.delete($0) },
                  add: add,
                  addManually: addManually,
                  dismissError: { session.dismissError() },
                  openSettings: { showingAppearance = true })
    }

    /// Discovered computers that aren't saved yet.
    private var nearby: [BonjourBrowser.Service] {
        browser.services.filter { service in
            !store.machines.contains { $0.bonjourName == service.name || ($0.host == service.host && $0.port == service.port) }
        }
    }

    // MARK: Actions

    /// From the panel: close it, then connect once it's gone (a sign-in sheet can't
    /// present while another sheet is still leaving).
    private func openRemote(_ machine: Machine) {
        panelMachine = nil
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            // Pick up a username typed in the panel.
            await connect(store.machines.first { $0.id == machine.id } ?? machine)
        }
    }

    private func addManually() {
        guard canAddAnother() else { return }
        editor = EditorRequest(mode: .add, machine: Machine(name: "", host: ""))
    }

    /// The free version keeps one computer; another one opens Shellet Pro instead.
    private func canAddAnother() -> Bool {
        guard !pro.isPro, let first = store.machines.first else { return true }
        Haptics.open()
        let online: Bool? = switch store.status(for: first) {
        case .online: true
        case .offline: false
        case .unknown: nil
        }
        proRequest = ProRequest(feature: .computers, machine: first, online: online)
        return false
    }

    private func add(_ service: BonjourBrowser.Service) {
        guard canAddAnother() else { return }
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
                Task { await start(machine, password: password.isEmpty ? nil : password) }
            }
        case .signIn:
            store.save(machine, password: password, rememberPassword: remember)
            Task { await start(machine, password: password) }
        }
    }

    private func connect(_ machine: Machine) async {
        guard connectingID == nil else { return }
        session.dismissError()
        if CredentialVault.hasPassword(for: machine.id) {
            guard let password = await CredentialVault.password(for: machine.id, machineName: machine.name) else {
                return // Face ID cancelled
            }
            await start(machine, password: password)
        } else {
            editor = EditorRequest(mode: .signIn, machine: machine)
        }
    }

    private func start(_ machine: Machine, password: String?) async {
        guard connectingID == nil else { return }
        connectingID = machine.id
        // The network may have changed since the last check (Wi-Fi off, left home):
        // find out which address answers right now before dialling.
        if machine.hasAwayHost {
            await store.check(machine)
        }
        // The away (Tailscale) address when only that one answered.
        var target = store.routed(machine)
        // At home, prefer the address Bonjour just found, in case DHCP gave the machine
        // a new one. Not when away: Bonjour can still list a Mac from the Wi-Fi it left.
        if store.route(for: machine) != .away, let name = machine.bonjourName,
           let live = browser.services.first(where: { $0.name == name && $0.isResolved }) {
            target.host = live.host ?? target.host
            target.port = live.port ?? target.port
        }
        session.connect(ConnectionConfig(host: target.host,
                                         port: target.port,
                                         username: target.username,
                                         password: password ?? "",
                                         displayName: machine.name,
                                         machineID: machine.id))
        // Macs: the session's Controls page and the display layout both use
        // Remote Login with the same account. Kept in memory for this session only.
        if machine.kind == .mac, let password {
            session.setControlCredentials(host: target.host, username: target.username, password: password)
            session.fetchDisplayArrangement(host: target.host, username: target.username,
                                            password: password, machineID: machine.id)
        }
    }

    #if DEBUG
    @MainActor private static var appliedLaunchArguments = false
    #endif

    /// Spike testing only: `-rlHost 127.0.0.1 -rlPort 5901 -rlPassword … -rlAutoConnect YES`.
    private func applyLaunchArguments() {
        #if DEBUG
        // Once per launch: the list's task runs again each time the list comes back.
        guard !Self.appliedLaunchArguments else { return }
        Self.appliedLaunchArguments = true
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "rlFakeSession") {
            session.pretendConnected(name: "Test Mac")
            return
        }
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
