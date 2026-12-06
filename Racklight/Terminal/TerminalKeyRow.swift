import SwiftTerm
import SwiftUI
import UIKit

/// The keys a phone keyboard doesn't have, for the terminal view they're attached to.
/// Ctrl stays on for the next key typed, then lets go, like the Mac's sticky keys.
@MainActor
@Observable
final class TerminalKeys {
    @ObservationIgnored weak var view: TerminalView? {
        didSet { watchControl() }
    }

    /// Ctrl is waiting for the next key.
    private(set) var control = false
    private(set) var keyboardUp = false

    @ObservationIgnored nonisolated(unsafe) private var resetObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private var keyboardObservers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        keyboardObservers = [
            center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.keyboardUp = true }
            },
            center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.keyboardUp = false }
            }
        ]
    }

    func send(_ bytes: [UInt8]) {
        view?.send(bytes)
    }

    func send(_ text: String) {
        view?.send(txt: text)
    }

    enum Arrow { case up, down, left, right }

    /// Arrows in the form the program asked for (full-screen programs like vim and
    /// less switch to "application" arrows).
    func arrow(_ arrow: Arrow) {
        guard let view else { return }
        let app = view.getTerminal().applicationCursor
        switch arrow {
        case .up: send(app ? EscapeSequences.moveUpApp : EscapeSequences.moveUpNormal)
        case .down: send(app ? EscapeSequences.moveDownApp : EscapeSequences.moveDownNormal)
        case .left: send(app ? EscapeSequences.moveLeftApp : EscapeSequences.moveLeftNormal)
        case .right: send(app ? EscapeSequences.moveRightApp : EscapeSequences.moveRightNormal)
        }
    }

    func toggleControl() {
        guard let view else { return }
        view.controlModifier.toggle()
        control = view.controlModifier
    }

    func toggleKeyboard() {
        guard let view else { return }
        if view.isFirstResponder {
            _ = view.resignFirstResponder()
        } else {
            _ = view.becomeFirstResponder()
        }
    }

    /// The terminal lets go of Ctrl itself once a key has used it.
    private func watchControl() {
        if let resetObserver { NotificationCenter.default.removeObserver(resetObserver) }
        resetObserver = NotificationCenter.default.addObserver(
            forName: .terminalViewControlModifierReset, object: view, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.control = false }
        }
    }

    deinit {
        let center = NotificationCenter.default
        if let resetObserver { center.removeObserver(resetObserver) }
        keyboardObservers.forEach(center.removeObserver)
    }
}

/// The row of extra keys under the terminal, sitting on top of the keyboard when it's up:
/// esc, ctrl, tab and a few symbols on the left (they scroll on narrow screens), the
/// arrows and the keyboard button always on the right.
struct TerminalKeyRow: View {
    let keys: TerminalKeys
    let palette: SkinPalette

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    key("esc", label: "Escape") { keys.send([0x1B]) }
                    controlKey
                    key(symbol: "arrow.right.to.line", label: "Tab") { keys.send([0x09]) }
                    ForEach(["~", "|", "/", "-"], id: \.self) { symbol in
                        key(symbol, label: symbol) { keys.send(symbol) }
                    }
                }
                .padding(.leading, 8)
                .padding(.trailing, 14)
            }
            // A soft edge where the row runs on, so it reads as scrollable.
            .mask(
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 18)
                }
            )

            HStack(spacing: 5) {
                RepeatKey(symbol: "arrow.left", label: "Left arrow", palette: palette) { keys.arrow(.left) }
                RepeatKey(symbol: "arrow.down", label: "Down arrow", palette: palette) { keys.arrow(.down) }
                RepeatKey(symbol: "arrow.up", label: "Up arrow", palette: palette) { keys.arrow(.up) }
                RepeatKey(symbol: "arrow.right", label: "Right arrow", palette: palette) { keys.arrow(.right) }
                key(symbol: keys.keyboardUp ? "keyboard.chevron.compact.down" : "keyboard",
                    label: keys.keyboardUp ? "Hide keyboard" : "Show keyboard") {
                    keys.toggleKeyboard()
                }
            }
            .padding(.trailing, 8)
        }
        .padding(.vertical, 6)
        .background(palette.background.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(palette.stroke).frame(height: palette.strokeWidth) }
    }

    private var controlKey: some View {
        Button {
            Haptics.choice()
            keys.toggleControl()
        } label: {
            Text("ctrl")
        }
        .buttonStyle(TerminalKeyStyle(palette: palette, on: keys.control))
        .accessibilityLabel("Control")
        .accessibilityValue(keys.control ? "On for the next key" : "Off")
        .accessibilityAddTraits(keys.control ? .isSelected : [])
    }

    private func key(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.key()
            action()
        } label: {
            Text(title)
        }
        .buttonStyle(TerminalKeyStyle(palette: palette))
        .accessibilityLabel(label)
    }

    private func key(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.key()
            action()
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(TerminalKeyStyle(palette: palette))
        .accessibilityLabel(label)
    }
}

/// A key in the row: small, in the look's card style. `on`: a held modifier.
private struct TerminalKeyStyle: ButtonStyle {
    let palette: SkinPalette
    var on = false

    func makeBody(configuration: Configuration) -> some View {
        TerminalKeyFace(palette: palette, on: on, pressed: configuration.isPressed) {
            configuration.label
        }
    }
}

private struct TerminalKeyFace<Label: View>: View {
    let palette: SkinPalette
    let on: Bool
    let pressed: Bool
    @ViewBuilder let label: Label

    var body: some View {
        label
            .font(.system(size: 15, weight: .medium, design: .monospaced))
            .foregroundStyle(on ? palette.onAccent : palette.text)
            .padding(.horizontal, 7)
            .frame(minWidth: 34, minHeight: 38)
            .paletteCard(palette, fill: on ? palette.accent : palette.surface)
            .brightness(pressed ? -0.08 : 0)
            .feelPressEffect(pressed)
            .contentShape(Rectangle())
    }
}

/// An arrow: one press on touch, then repeats while held, like a keyboard's arrow keys.
private struct RepeatKey: View {
    let symbol: String
    let label: String
    let palette: SkinPalette
    let action: () -> Void

    @State private var repeating: Task<Void, Never>?

    var body: some View {
        TerminalKeyFace(palette: palette, on: false, pressed: repeating != nil) {
            Image(systemName: symbol)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard repeating == nil else { return }
                    Haptics.key()
                    action()
                    repeating = Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        while !Task.isCancelled {
                            action()
                            try? await Task.sleep(for: .milliseconds(70))
                        }
                    }
                }
                .onEnded { _ in stop() }
        )
        .onDisappear { stop() }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    private func stop() {
        repeating?.cancel()
        repeating = nil
    }
}
