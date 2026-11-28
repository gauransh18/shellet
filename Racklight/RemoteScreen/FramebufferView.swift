import RoyalVNCKit
import UIKit

/// Shows the remote framebuffer (via `layer.contents`) and takes keyboard input.
///
/// It is a `UIKeyInput` so the software keyboard can type into it, and it handles
/// hardware keyboard presses directly so modifiers and special keys reach the server.
final class FramebufferView: UIView, UIKeyInput {
    var onText: ((String) -> Void)?
    var onKeys: (([VNCKeyCode]) -> Void)?
    var onKeyDown: ((VNCKeyCode) -> Void)?
    var onKeyUp: ((VNCKeyCode) -> Void)?

    /// Hardware keys currently held, so key-up releases exactly what key-down sent.
    private var heldKeys: [UIKeyboardHIDUsage: [VNCKeyCode]] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.contentsGravity = .resize
        layer.minificationFilter = .trilinear
        layer.magnificationFilter = .linear
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: UIKeyInput

    override var canBecomeFirstResponder: Bool { true }
    var hasText: Bool { true }
    func insertText(_ text: String) { onText?(text) }
    func deleteBackward() { onKeys?([.delete]) }

    var autocapitalizationType: UITextAutocapitalizationType = .none
    var autocorrectionType: UITextAutocorrectionType = .no
    var spellCheckingType: UITextSpellCheckingType = .no
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    var smartInsertDeleteType: UITextSmartInsertDeleteType = .no
    var keyboardType: UIKeyboardType = .asciiCapable
    var returnKeyType: UIReturnKeyType = .default

    // MARK: Hardware keyboard

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            guard let key = press.key, let codes = Self.keyCodes(for: key) else {
                unhandled.insert(press)
                continue
            }
            heldKeys[key.keyCode] = codes
            codes.forEach { onKeyDown?($0) }
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        releaseKeys(presses, with: event, ended: true)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        releaseKeys(presses, with: event, ended: false)
    }

    private func releaseKeys(_ presses: Set<UIPress>, with event: UIPressesEvent?, ended: Bool) {
        var unhandled = Set<UIPress>()
        for press in presses {
            guard let key = press.key, let codes = heldKeys.removeValue(forKey: key.keyCode) else {
                unhandled.insert(press)
                continue
            }
            codes.reversed().forEach { onKeyUp?($0) }
        }
        guard !unhandled.isEmpty else { return }
        if ended {
            super.pressesEnded(unhandled, with: event)
        } else {
            super.pressesCancelled(unhandled, with: event)
        }
    }

    private static func keyCodes(for key: UIKey) -> [VNCKeyCode]? {
        switch key.keyCode {
        case .keyboardLeftShift, .keyboardRightShift: return [.shift]
        case .keyboardLeftControl, .keyboardRightControl: return [.control]
        case .keyboardLeftAlt, .keyboardRightAlt: return [.option]
        case .keyboardLeftGUI, .keyboardRightGUI: return [.command]
        case .keyboardReturnOrEnter, .keypadEnter: return [.return]
        case .keyboardEscape: return [.escape]
        case .keyboardTab: return [.tab]
        case .keyboardDeleteOrBackspace: return [.delete]
        case .keyboardDeleteForward: return [.forwardDelete]
        case .keyboardLeftArrow: return [.leftArrow]
        case .keyboardRightArrow: return [.rightArrow]
        case .keyboardUpArrow: return [.upArrow]
        case .keyboardDownArrow: return [.downArrow]
        case .keyboardHome: return [.home]
        case .keyboardEnd: return [.end]
        case .keyboardPageUp: return [.pageUp]
        case .keyboardPageDown: return [.pageDown]
        case .keyboardSpacebar: return [.space]
        case .keyboardF1: return [.f1]
        case .keyboardF2: return [.f2]
        case .keyboardF3: return [.f3]
        case .keyboardF4: return [.f4]
        case .keyboardF5: return [.f5]
        case .keyboardF6: return [.f6]
        case .keyboardF7: return [.f7]
        case .keyboardF8: return [.f8]
        case .keyboardF9: return [.f9]
        case .keyboardF10: return [.f10]
        case .keyboardF11: return [.f11]
        case .keyboardF12: return [.f12]
        case .keyboardCapsLock: return nil
        default:
            // With Cmd/Ctrl/Opt held, send the unmodified character (Cmd-C, not "ç").
            let flags = key.modifierFlags
            let chordHeld = flags.contains(.command) || flags.contains(.control) || flags.contains(.alternate)
            let text = chordHeld ? key.charactersIgnoringModifiers : key.characters
            guard text.count == 1 else { return nil }
            let codes = VNCKeyCode.keyCodesFrom(characters: text)
            return codes.isEmpty ? nil : codes
        }
    }
}
