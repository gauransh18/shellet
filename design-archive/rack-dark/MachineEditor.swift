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
                    Section("Computer") {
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
                    }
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
                } header: {
                    Text("Sign in")
                } footer: {
                    Text(draft.kind == .mac
                         ? "Use the account you log in to on that Mac. Saved passwords stay in this device's Keychain and need Face ID to use."
                         : "Saved passwords stay in this device's Keychain and need Face ID to use.")
                }

                if request.mode == .add {
                    Section {
                        Button {
                            finish(connect: true)
                        } label: {
                            Label("Add and connect", systemImage: "bolt.fill")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(LEDButtonStyle())
                        .disabled(!isValid)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .scrollContentBackground(.hidden)
            .background { RackBackdrop(glow: Theme.accent(for: draft.name.isEmpty ? draft.host : draft.name)) }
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

/// The machine's glyph in its own colour, lit up at the top of the sheet. The colour
/// follows the name as you type it.
private struct EditorHero: View {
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
