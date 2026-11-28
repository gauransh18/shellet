import Foundation

/// Keys and defaults for everything on the Config page. Views read them with
/// `@AppStorage(Preferences.x)`; UIKit code reads them through the accessors.
enum Preferences {
    // Trackpad
    static let pointerSpeed = "trackpad.sensitivity"          // 0.4 … 2.5
    static let naturalScrolling = "trackpad.naturalScrolling"
    static let reactiveGrid = "trackpad.grid"
    static let padShowsScreen = "pad.showsScreen"
    static let showsModifiers = "keys.showsModifiers"
    static let seenTutorial = "tutorial.seen"

    // Screen
    static let zoomLens = "screen.lens"
    static let lensMagnification = "screen.lensMagnification" // 1.5 … 4
    static let followTyping = "screen.followTyping"

    // Session
    static let page = "session.page"
    static let screenInput = "screen.input"

    static var pointerSpeedValue: CGFloat { CGFloat(double(pointerSpeed, default: 1)) }
    static var naturalScrollingOn: Bool { bool(naturalScrolling, default: true) }
    static var zoomLensOn: Bool { bool(zoomLens, default: true) }
    static var lensMagnificationValue: CGFloat { CGFloat(double(lensMagnification, default: 2.5)) }
    static var followTypingOn: Bool { bool(followTyping, default: true) }

    private static func bool(_ key: String, default value: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }

    private static func double(_ key: String, default value: Double) -> Double {
        UserDefaults.standard.object(forKey: key) as? Double ?? value
    }
}
