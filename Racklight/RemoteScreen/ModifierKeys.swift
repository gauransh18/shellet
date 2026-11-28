import RoyalVNCKit
import SwiftUI

/// The Mac's modifier keys, in the order a Mac keyboard has them.
enum MacModifier: String, CaseIterable, Identifiable {
    case control, option, shift, command

    var id: String { rawValue }

    var key: VNCKeyCode {
        switch self {
        case .control: .control
        case .option: .option
        case .shift: .shift
        case .command: .command
        }
    }

    var symbol: String {
        switch self {
        case .control: "⌃"
        case .option: "⌥"
        case .shift: "⇧"
        case .command: "⌘"
        }
    }

    var title: String { rawValue.capitalized }
}

/// ⌃ ⌥ ⇧ ⌘ and Tab, above the keys. Tap a modifier for the next key or click
/// (it lights up); double-tap to hold it down until you tap it again (it fills).
/// Held modifiers stay down on the Mac, so they work with the keyboard, the
/// trackpad, touches on the screen and the gesture buttons alike.
struct ModifierRow: View {
    let session: VNCSession

    @Environment(\.skin) private var skin
    @State private var lastTap: [MacModifier: Date] = [:]

    var body: some View {
        let p = skin.palette
        VStack(spacing: 6) {
            if let hint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(p.secondary)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
            }
            HStack(spacing: 6) {
                ForEach(MacModifier.allCases) { modifier in
                    let hold = session.heldModifiers[modifier]
                    Button {
                        tap(modifier)
                    } label: {
                        VStack(spacing: 1) {
                            Text(modifier.symbol).font(.system(size: 16, weight: .semibold))
                            Text(modifier.rawValue).font(.system(size: 9, weight: .medium))
                        }
                    }
                    .buttonStyle(ModifierKeyStyle(palette: p, hold: hold))
                    .accessibilityLabel(modifier.title)
                    .accessibilityValue(hold == .locked ? "Held" : hold == .once ? "On for the next key" : "")
                    .accessibilityHint("Tap for the next key or click. Double-tap to hold it down.")
                }
                Button {
                    Haptics.key()
                    session.press([.tab])
                } label: {
                    VStack(spacing: 1) {
                        Image(systemName: "arrow.right.to.line").font(.system(size: 14, weight: .semibold))
                        Text("tab").font(.system(size: 9, weight: .medium))
                    }
                }
                .buttonStyle(ModifierKeyStyle(palette: p, hold: nil))
                .accessibilityLabel("Tab")
            }
        }
        .animation(Feel.swap, value: hint)
    }

    /// Says what the lit keys will do, while any is on.
    private var hint: String? {
        func symbols(_ hold: VNCSession.ModifierHold) -> String {
            MacModifier.allCases.filter { session.heldModifiers[$0] == hold }.map(\.symbol).joined()
        }
        let once = symbols(.once), locked = symbols(.locked)
        switch (once.isEmpty, locked.isEmpty) {
        case (true, true): return nil
        case (false, true): return "\(once) for the next key or click · double-tap to hold"
        case (true, false): return "\(locked) held down · tap to let go"
        case (false, false): return "\(locked) held · \(once) for the next key or click"
        }
    }

    private func tap(_ modifier: MacModifier) {
        let now = Date()
        let quick = lastTap[modifier].map { now.timeIntervalSince($0) < 0.35 } ?? false
        lastTap[modifier] = now
        switch session.heldModifiers[modifier] {
        case nil:
            Haptics.key()
            session.setModifier(modifier, .once)
        case .once:
            // A second quick tap holds it; a later one changes your mind.
            Haptics.choice()
            session.setModifier(modifier, quick ? .locked : nil)
        case .locked:
            Haptics.choice()
            session.setModifier(modifier, nil)
        }
    }
}

/// A modifier key: plain when up, outlined in the accent for the next key, filled
/// when held.
private struct ModifierKeyStyle: ButtonStyle {
    let palette: SkinPalette
    let hold: VNCSession.ModifierHold?

    func makeBody(configuration: Configuration) -> some View {
        let p = palette
        let shape = RoundedRectangle(cornerRadius: min(p.radius, 10), style: .continuous)
        return configuration.label
            .foregroundStyle(hold == .locked ? p.onAccent : hold == .once ? p.accent : p.text)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(hold == .locked ? p.accent : p.surface, in: shape)
            .overlay(shape.strokeBorder(hold == .once ? p.accent : p.stroke,
                                        lineWidth: hold == .once ? 2 : p.strokeWidth))
            .brightness(configuration.isPressed ? -0.06 : 0)
            .feelPressEffect(configuration.isPressed)
            .contentShape(shape)
    }
}

/// The key that shows or hides the modifier row. Hiding it lets go of any held
/// modifier, so nothing stays down on the Mac out of sight.
struct ModifierToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            Haptics.choice()
            isOn.toggle()
        } label: {
            Image(systemName: "command")
        }
        .accessibilityLabel(isOn ? "Hide modifier keys" : "Show modifier keys")
    }
}
