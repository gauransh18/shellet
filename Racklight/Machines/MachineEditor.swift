import SwiftUI

/// What the editor sheet is for.
struct EditorRequest: Identifiable {
    enum Mode { case add, edit, signIn }

    let mode: Mode
    var machine: Machine
    var id: Machine.ID { machine.id }
}

/// Add or edit a machine, or just ask for its password before connecting.
struct MachineEditor: View {
    let request: EditorRequest
    let hasSavedPassword: Bool
    /// (machine, password, remember, connect now)
    let onDone: (Machine, String, Bool, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.skin) private var skin
    @State private var draft: Machine
    @State private var portText: String
    @State private var password = ""
    @State private var remember = true
    @State private var finding = false
    @State private var findFailed = false
    @State private var proRequest: ProRequest?
    @Environment(ProStore.self) private var pro
    @FocusState private var focus: Field?

    private enum Field { case name, host, away, username, password }

    /// Read once: whether the Tailscale app's VPN is on on this device.
    private let tailscaleOn = Tailscale.isOn

    init(request: EditorRequest, hasSavedPassword: Bool,
         onDone: @escaping (Machine, String, Bool, Bool) -> Void) {
        self.request = request
        self.hasSavedPassword = hasSavedPassword
        self.onDone = onDone
        // One-time seeds: the sheet edits its own copy and hands it back in `onDone`.
        // A new request presents a new sheet, so later changes to `request` aren't expected.
        _draft = State(initialValue: request.machine)
        _portText = State(initialValue: String(request.machine.port))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    skin.editorHero(draft)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                if request.mode != .signIn {
                    Section {
                        TextField("Name", text: $draft.name)
                            .focused($focus, equals: .name)
                        TextField("Host name or IP address", text: $draft.host)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .host)
                        LabeledContent("Port") {
                            TextField("5900", text: $portText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                        Picker("Type", selection: $draft.kind) {
                            ForEach(Machine.Kind.allCases) { Text($0.label).tag($0) }
                        }
                    } header: {
                        skin.editorHeader("Computer")
                    }
                    // Console draws bare rows: grouped forms round their sections, and that
                    // look has no rounded corners.
                    .listRowBackground(skin.editorRowBackground)

                    awaySection
                }

                Section {
                    if draft.kind == .mac {
                        TextField("Mac account name", text: $draft.username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .username)
                    }
                    SecureField(hasSavedPassword ? "Saved — leave blank to keep" : "Password", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .onSubmit { if request.mode == .signIn, isValid { finish(connect: true) } }
                    Toggle("Remember password", isOn: $remember)
                        .tint(skin.toggleTint)
                } header: {
                    skin.editorHeader("Sign in")
                } footer: {
                    Text(draft.kind == .mac
                         ? "Use the account you log in to on that Mac. Saved passwords stay in this device's Keychain and need Face ID to use."
                         : "Saved passwords stay in this device's Keychain and need Face ID to use.")
                }
                .listRowBackground(skin.editorRowBackground)

                if request.mode == .add {
                    Section {
                        Button {
                            finish(connect: true)
                        } label: {
                            Text("Add and connect")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(SkinPrimaryStyle(skin: skin))
                        .disabled(!isValid)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .scrollContentBackground(.hidden)
            .background { skin.backdrop(seed: skin == .neon ? (draft.name.isEmpty ? draft.host : draft.name) : "") }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(request.mode == .signIn ? "Connect" : "Save") {
                        finish(connect: request.mode == .signIn)
                    }
                    .disabled(!isValid)
                }
            }
            .preferredColorScheme(skin.colorScheme)
            .onAppear {
                switch request.mode {
                case .add: focus = draft.host.isEmpty ? .host : (draft.kind == .mac ? .username : .password)
                case .signIn: focus = draft.kind == .mac && draft.username.isEmpty ? .username : .password
                case .edit: break
                }
            }
            .proPaywall($proRequest)
        }
    }

    /// A second address for when the first doesn't answer, e.g. through Tailscale.
    @ViewBuilder
    private var awaySection: some View {
        if pro.isPro {
            awayFields
        } else {
            // Part of Shellet Pro: the row opens the paywall, led by this computer.
            Section {
                Button {
                    Haptics.open()
                    proRequest = ProRequest(feature: .away, machine: draft.name.isEmpty ? nil : draft)
                } label: {
                    LabeledContent {
                        Text("Shellet Pro")
                    } label: {
                        Label("Reach it from anywhere", systemImage: "globe")
                    }
                }
            } header: {
                skin.editorHeader("Away from home")
            } footer: {
                Text("With Shellet Pro, Shellet reaches this computer through Tailscale when you're away from home.")
            }
            .listRowBackground(skin.editorRowBackground)
        }
    }

    private var awayFields: some View {
        Section {
            TextField("Tailscale name or 100.x address", text: awayText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .away)
            if tailscaleOn, !draft.hasAwayHost {
                Button {
                    Task { await findOnTailscale() }
                } label: {
                    HStack {
                        Label("Find it on Tailscale", systemImage: "magnifyingglass")
                        if finding {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(finding || (draft.host.isEmpty && draft.name.isEmpty))
            }
        } header: {
            skin.editorHeader("Away from home")
        } footer: {
            Text(awayFooter)
        }
        .listRowBackground(skin.editorRowBackground)
    }

    private var awayText: Binding<String> {
        Binding(get: { draft.awayHost ?? "" },
                set: { draft.awayHost = $0; findFailed = false })
    }

    private var awayFooter: String {
        if findFailed {
            return "Couldn't find it. Open Tailscale on the Mac and copy its address, or check the Mac is signed in to the same Tailscale account."
        }
        if tailscaleOn {
            return "Tailscale is on. When the address above doesn't answer, Shellet uses this one, so you can reach the Mac from anywhere."
        }
        return "To reach this computer from anywhere, install Tailscale on it and on this iPhone, and sign both in to the same account. Then add its Tailscale address here."
    }

    private func findOnTailscale() async {
        finding = true
        findFailed = false
        let found = await Tailscale.find(draft)
        finding = false
        if let found {
            Haptics.choice()
            draft.awayHost = found
        } else {
            findFailed = true
        }
    }

    private var title: String {
        switch request.mode {
        case .add: "Add computer"
        case .edit: "Edit computer"
        case .signIn: "Sign in" // the hero above the form already names the machine
        }
    }

    private var port: UInt16? {
        UInt16(portText.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil }
    }

    private var isValid: Bool {
        !draft.host.trimmingCharacters(in: .whitespaces).isEmpty && port != nil
    }

    private func finish(connect: Bool) {
        var machine = draft
        machine.host = machine.host.trimmingCharacters(in: .whitespaces)
        machine.name = machine.name.trimmingCharacters(in: .whitespaces)
        if machine.name.isEmpty { machine.name = machine.host }
        let away = machine.awayHost?.trimmingCharacters(in: .whitespaces) ?? ""
        machine.awayHost = away.isEmpty ? nil : away
        machine.port = port ?? 5900
        onDone(machine, password, remember, connect)
        dismiss()
    }
}
