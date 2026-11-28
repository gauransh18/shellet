import Foundation
import RoyalVNCKit

/// The Mac trackpad gestures Racklight's pad understands, and the macOS keyboard
/// shortcut each one sends over VNC. The shortcuts are macOS's own defaults
/// (System Settings › Keyboard › Keyboard Shortcuts › Mission Control); a Mac with
/// custom shortcuts will need them changed back.
///
/// RoyalVNCKit swaps ⌘ and ⌥ for their Apple Remote Desktop key codes on its own,
/// so `.command` here is right for Mac Screen Sharing.
enum MacGesture: String, CaseIterable, Identifiable {
    /// Three fingers up.
    case missionControl
    /// Three-finger double tap.
    case appExpose
    /// Three fingers left: the space to the right comes in.
    case nextSpace
    /// Three fingers right.
    case previousSpace
    /// Three fingers down.
    case escape
    /// Two fingers right, like going back in Safari.
    case back
    /// Two fingers left.
    case forward

    var id: String { rawValue }

    var title: String {
        switch self {
        case .missionControl: "Mission Control"
        case .appExpose: "App Exposé"
        case .nextSpace: "Next Space"
        case .previousSpace: "Previous Space"
        case .escape: "Esc"
        case .back: "Back"
        case .forward: "Forward"
        }
    }

    /// How to do it on the pad, for the legend.
    var hint: String {
        switch self {
        case .missionControl: "3 fingers up"
        case .appExpose: "3-finger double tap"
        case .nextSpace: "3 fingers left"
        case .previousSpace: "3 fingers right"
        case .escape: "3 fingers down"
        case .back: "2 fingers right"
        case .forward: "2 fingers left"
        }
    }

    var symbol: String {
        switch self {
        case .missionControl: "rectangle.3.group"
        case .appExpose: "square.stack.3d.up"
        case .nextSpace: "arrow.right.to.line"
        case .previousSpace: "arrow.left.to.line"
        case .escape: "escape"
        case .back: "chevron.backward"
        case .forward: "chevron.forward"
        }
    }

    /// Pressed in order, released in reverse (`VNCSession.press`).
    var keys: [VNCKeyCode] {
        switch self {
        case .missionControl: [.control, .upArrow]
        case .appExpose: [.control, .downArrow]
        case .nextSpace: [.control, .rightArrow]
        case .previousSpace: [.control, .leftArrow]
        case .escape: [.escape]
        case .back: [.command] + VNCKeyCode.keyCodesFrom(characters: "[")
        case .forward: [.command] + VNCKeyCode.keyCodesFrom(characters: "]")
        }
    }

    /// A three-finger swipe in a direction (points, y down), if it was long enough.
    static func threeFingerSwipe(_ translation: CGSize) -> MacGesture? {
        let threshold: CGFloat = 40
        if abs(translation.height) > abs(translation.width) {
            guard abs(translation.height) > threshold else { return nil }
            return translation.height < 0 ? .missionControl : .escape
        } else {
            guard abs(translation.width) > threshold else { return nil }
            return translation.width < 0 ? .nextSpace : .previousSpace
        }
    }

    /// A two-finger sideways swipe, if it was long enough.
    static func twoFingerSwipe(_ dx: CGFloat) -> MacGesture? {
        guard abs(dx) > 60 else { return nil }
        return dx > 0 ? .back : .forward
    }
}

extension VNCSession {
    /// Sends the gesture's shortcut.
    func perform(_ gesture: MacGesture) {
        #if DEBUG
        print("[racklight] gesture \(gesture.rawValue) → keys \(gesture.keys.map(\.rawValue))")
        #endif
        press(gesture.keys)
    }
}
