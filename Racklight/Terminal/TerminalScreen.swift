import SwiftTerm
import SwiftUI
import UIKit

/// A terminal on one computer, full screen. Connects over SSH with the account and
/// password it's given; with none saved, it asks for them first. Works with Macs
/// (Remote Login) and anything else running an SSH server.
struct TerminalScreen: View {
    let machine: Machine
    /// The address to dial: the home one, or the away one when only that answers.
    let host: String
    /// Saves an account name typed here back onto the computer.
    var onUsername: ((String) -> Void)?

    @Environment(\.skin) private var skin
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shell = ShellSession()
    @State private var keys = TerminalKeys()
    @State private var username: String
    @State private var password: String
    @State private var asking = false
    @FocusState private var focus: Field?

    private enum Field { case username, password }

    /// `password`: one already in hand (a live session's), so nothing is asked.
    init(machine: Machine, host: String, password: String? = nil,
         onUsername: ((String) -> Void)? = nil) {
        self.machine = machine
        self.host = host
        self.onUsername = onUsername
        _username = State(initialValue: machine.username)
        _password = State(initialValue: password ?? "")
    }

    var body: some View {
        let p = skin.palette
        NavigationStack {
            VStack(spacing: 0) {
                screen(p)
                // Esc, ctrl, tab and arrows: on top of the keyboard, or at the bottom
                // when it's down.
                if shell.phase == .open {
                    TerminalKeyRow(keys: keys, palette: p)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? Feel.reduced : Feel.panel, value: shell.phase == .open)
            .background(p.background.ignoresSafeArea())
            .navigationTitle(machine.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(skin.colorScheme)
        .tint(skin.tint)
        .task { await begin() }
        .onDisappear { shell.stop() }
    }

    /// The terminal, with whatever covers it: sign-in, connecting, or how it ended.
    private func screen(_ p: SkinPalette) -> some View {
        ZStack {
            TerminalHost(shell: shell, keys: keys, palette: p, isActive: shell.phase == .open)
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .opacity(shell.phase == .open || isEnded ? 1 : 0)
                .ignoresSafeArea(.container, edges: .bottom)

            if asking {
                signIn(p)
            } else if shell.phase == .connecting || shell.phase == .idle {
                connecting(p)
            } else if case .ended(let message) = shell.phase {
                ended(p, message: message)
            }
        }
    }

    private var isEnded: Bool {
        if case .ended = shell.phase { return true }
        return false
    }

    // MARK: Connecting

    /// Uses what's at hand: a live session's password, or the saved one (Face ID).
    /// Asks only when there's no account name or no password.
    private func begin() async {
        if password.isEmpty, !username.isEmpty, CredentialVault.hasPassword(for: machine.id),
           let saved = await CredentialVault.password(for: machine.id, machineName: machine.name) {
            password = saved
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "rlMockTerminal") {
            connect()
            return
        }
        #endif
        if username.isEmpty || password.isEmpty {
            asking = true
            focus = username.isEmpty ? .username : .password
        } else {
            connect()
        }
    }

    private func connect() {
        asking = false
        focus = nil
        let name = username.trimmingCharacters(in: .whitespaces)
        if name != machine.username, !name.isEmpty { onUsername?(name) }
        shell.start(host: host, username: name, password: password, machineID: machine.id)
    }

    // MARK: States

    private func signIn(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sign in to \(machine.name)")
                .font(p.titleFont)
                .textCase(p.uppercaseLabels ? .uppercase : nil)
                .foregroundStyle(p.text)
            Text(machine.kind == .mac
                 ? "The account you log in to on that Mac. Remote Login must be on."
                 : "An account on that computer. Its SSH server must be running.")
                .font(.subheadline)
                .foregroundStyle(p.secondary)
            TextField("Account name", text: $username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .username)
                .submitLabel(.next)
                .onSubmit { focus = .password }
                .padding(12)
                .paletteCard(p)
            SecureField("Password", text: $password)
                .textContentType(.password)
                .focused($focus, equals: .password)
                .submitLabel(.go)
                .onSubmit { if canConnect { connect() } }
                .padding(12)
                .paletteCard(p)
            Button("Open terminal") { connect() }
                .buttonStyle(PaletteTileButtonStyle(palette: p, filled: true))
                .disabled(!canConnect)
        }
        .padding(20)
        .frame(maxWidth: 480)
    }

    private var canConnect: Bool {
        !username.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
    }

    private func connecting(_ p: SkinPalette) -> some View {
        VStack(spacing: 14) {
            MascotScuttle(size: 72)
            Text("Opening a terminal on \(machine.name)")
                .font(.subheadline)
                .foregroundStyle(p.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }

    private func ended(_ p: SkinPalette, message: String?) -> some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    Mascot(pose: message == nil ? .sleep : .worried, size: 48, arrives: false)
                    Text(message ?? "The shell closed.")
                        .font(.subheadline)
                        .foregroundStyle(p.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 10) {
                    Button("Open again") { connect() }
                        .buttonStyle(PaletteTileButtonStyle(palette: p, filled: true))
                    if message != nil {
                        Button("Change account") { asking = true; focus = .username }
                            .buttonStyle(PaletteTileButtonStyle(palette: p))
                    }
                }
            }
            .padding(16)
            .background(p.surface.opacity(0.97).ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(p.stroke).frame(height: 1) }
        }
    }
}

/// SwiftTerm's terminal view, in the current look's colours. Keystrokes go to the shell;
/// what the shell prints comes back here.
private struct TerminalHost: UIViewRepresentable {
    let shell: ShellSession
    let keys: TerminalKeys
    let palette: SkinPalette
    let isActive: Bool

    func makeCoordinator() -> Coordinator { Coordinator(shell: shell) }

    func makeUIView(context: Context) -> TerminalView {
        let view = TerminalView(frame: .zero)
        view.terminalDelegate = context.coordinator
        view.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        view.nativeBackgroundColor = UIColor(palette.background)
        view.nativeForegroundColor = UIColor(palette.text)
        view.caretColor = UIColor(palette.accent)
        view.optionAsMetaKey = true
        // Our own key row replaces SwiftTerm's stock one.
        view.inputAccessoryView = nil
        keys.view = view
        shell.output = { [weak view] bytes in view?.feed(byteArray: bytes) }
        return view
    }

    func updateUIView(_ view: TerminalView, context: Context) {
        // The keyboard comes up when the shell opens, and goes when it ends. In between
        // it's the user's: the key row can put it away.
        if isActive, !context.coordinator.focused {
            context.coordinator.focused = true
            DispatchQueue.main.async { _ = view.becomeFirstResponder() }
        } else if !isActive {
            context.coordinator.focused = false
            if view.isFirstResponder { _ = view.resignFirstResponder() }
        }
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        let shell: ShellSession
        /// Whether the keyboard was brought up for the open shell.
        var focused = false

        init(shell: ShellSession) { self.shell = shell }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            MainActor.assumeIsolated { shell.send(data) }
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            MainActor.assumeIsolated { shell.resize(cols: newCols, rows: newRows) }
        }

        func clipboardCopy(source: TerminalView, content: Data) {
            guard let text = String(data: content, encoding: .utf8) else { return }
            MainActor.assumeIsolated { UIPasteboard.general.string = text }
        }

        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            guard let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()) else { return }
            MainActor.assumeIsolated { UIApplication.shared.open(url) }
        }

        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func bell(source: TerminalView) { MainActor.assumeIsolated { Haptics.choice() } }
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
