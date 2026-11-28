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
    @State private var draft: Machine
    @State private var portText: String
    @State private var password = ""
    @State private var remember = true
    @FocusState private var focus: Field?

    private enum Field { case name, host, username, password }

    init(request: EditorRequest, hasSavedPassword: Bool,
         onDone: @escaping (Machine, String, Bool, Bool) -> Void) {
        self.request = request
        self.hasSavedPassword = hasSavedPassword
        self.onDone = onDone
        _draft = State(initialValue: request.machine)
        _portText = State(initialValue: String(request.machine.port))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    EditorHero(machine: draft)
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
                        Text("[ Unit ]").telemetry(.caption2, weight: .semibold)
                    }
                    // Clear rows: grouped forms round their sections, and this look has no
                    // rounded corners. Rows read as lines on the console instead.
                    .listRowBackground(Color.clear)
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
                        .tint(Theme.dim)
                } header: {
                    Text("[ Credentials ]").telemetry(.caption2, weight: .semibold)
                } footer: {
                    Text(draft.kind == .mac
                         ? "Use the account you log in to on that Mac. Saved passwords stay in this device's Keychain and need Face ID to use."
                         : "Saved passwords stay in this device's Keychain and need Face ID to use.")
                }
                .listRowBackground(Color.clear)

                if request.mode == .add {
                    Section {
                        Button {
                            finish(connect: true)
                        } label: {
                            Text("Add and connect")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(CommandButtonStyle())
                        .disabled(!isValid)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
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
            .onAppear {
                switch request.mode {
                case .add: focus = draft.host.isEmpty ? .host : (draft.kind == .mac ? .username : .password)
                case .signIn: focus = draft.kind == .mac && draft.username.isEmpty ? .username : .password
                case .edit: break
                }
            }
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
        machine.port = port ?? 5900
        onDone(machine, password, remember, connect)
        dismiss()
    }
}

/// The machine's glyph in a ruled square with corner marks, its name set heavy
/// underneath.
private struct EditorHero: View {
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
