import CoreHaptics
import UIKit

/// Every haptic in Racklight, named for what happened rather than how it feels, so
/// the same event always feels the same. Built with Core Haptics so each one has its
/// own shape (a crisp click, a double tap for right-click, a weighted grab, a swoosh
/// for Mac gestures); falls back to UIKit's generators where Core Haptics isn't
/// available. Off when the user turns haptics off in Config.
@MainActor
enum Haptics {
    static let enabledKey = "haptics.enabled"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    // MARK: Events

    /// A left click landed on the Mac: short and crisp, like a trackpad click.
    static func click() { play(.click) { impact(.rigid, 0.8) } }
    /// A right click: two quick taps, told apart without looking.
    static func secondaryClick() { play(.secondaryClick) { impact(.medium, 0.9) } }
    /// Mouse button held down to drag: a firm, low thunk.
    static func grab() { play(.grab) { impact(.heavy, 0.8) } }
    /// Drag released: a soft let-go.
    static func drop() { play(.drop) { impact(.soft, 0.6) } }
    /// Scrolling: a fine detent every few wheel steps, at most ~25 a second.
    static func scrollTick() {
        let now = CACurrentMediaTime()
        guard now - lastTick > 0.04 else { return }
        lastTick = now
        play(.scrollTick) { impact(.light, 0.35) }
    }
    /// The pointer ran into the edge of the screen or the selected display: a dull bump.
    static func edge() { play(.edge) { impact(.rigid, 0.5) } }
    /// A Mac gesture fired (Mission Control, Spaces, App Exposé, back…): a short
    /// swell into a tap, like the gesture landing.
    static func gesture() { play(.gesture) { impact(.medium, 1) } }
    /// A key sent from the app (esc, quick keys).
    static func key() { play(.key) { impact(.light, 0.6) } }
    /// A choice changed: page, input mode, display, a toggle, a slider detent.
    static func choice() {
        guard isEnabled else { return }
        selection.selectionChanged()
        selection.prepare()
    }
    /// Something that changes the whole view (a sheet, full screen).
    static func open() { play(.open) { impact(.soft, 0.8) } }

    static func success() { notify(.success) }
    static func warning() { notify(.warning) }
    static func error() { notify(.error) }

    /// Call when a surface that sends haptics appears, so the first one isn't late.
    static func prepare() {
        guard isEnabled else { return }
        _ = engine
        selection.prepare()
    }

    // MARK: Patterns

    private enum Shape: CaseIterable {
        case click, secondaryClick, grab, drop, scrollTick, edge, gesture, key, open

        var events: [CHHapticEvent] {
            func tap(_ intensity: Float, _ sharpness: Float, at time: TimeInterval = 0) -> CHHapticEvent {
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                ], relativeTime: time)
            }
            func hum(_ intensity: Float, _ sharpness: Float, at time: TimeInterval, for duration: TimeInterval) -> CHHapticEvent {
                CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                ], relativeTime: time, duration: duration)
            }
            switch self {
            case .click: return [tap(0.8, 0.85)]
            case .secondaryClick: return [tap(0.75, 0.9), tap(0.55, 0.9, at: 0.07)]
            case .grab: return [tap(0.9, 0.45), hum(0.35, 0.15, at: 0.01, for: 0.07)]
            case .drop: return [tap(0.45, 0.25)]
            case .scrollTick: return [tap(0.28, 1)]
            case .edge: return [tap(0.6, 0.1)]
            case .gesture: return [hum(0.25, 0.3, at: 0, for: 0.09), tap(0.85, 0.6, at: 0.09)]
            case .key: return [tap(0.5, 0.7)]
            case .open: return [tap(0.5, 0.35)]
            }
        }

        /// The gesture swell ramps up into its tap.
        var curves: [CHHapticParameterCurve] {
            guard self == .gesture else { return [] }
            return [CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: 0, value: 0.2), .init(relativeTime: 0.09, value: 1),
            ], relativeTime: 0)]
        }
    }

    private static var supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private static var patterns: [Shape: CHHapticPattern] = [:]
    private static var lastTick: CFTimeInterval = 0

    private static var engine: CHHapticEngine? = {
        guard supportsCoreHaptics, let engine = try? CHHapticEngine() else { return nil }
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        // The system stops the engine when the app goes to the background or audio
        // is interrupted; start it again on the next haptic.
        engine.resetHandler = { try? engine.start() }
        engine.stoppedHandler = { _ in }
        try? engine.start()
        for shape in Shape.allCases {
            patterns[shape] = try? CHHapticPattern(events: shape.events, parameterCurves: shape.curves)
        }
        return engine
    }()

    private static func play(_ shape: Shape, fallback: () -> Void) {
        guard isEnabled else { return }
        guard let engine, let pattern = patterns[shape] else { return fallback() }
        do {
            try engine.start()
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            fallback()
        }
    }

    // MARK: UIKit fallback

    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()
    private static var impacts: [UIImpactFeedbackGenerator.FeedbackStyle: UIImpactFeedbackGenerator] = [:]

    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, _ intensity: CGFloat) {
        let generator = impacts[style] ?? UIImpactFeedbackGenerator(style: style)
        impacts[style] = generator
        generator.impactOccurred(intensity: intensity)
        generator.prepare()
    }

    private static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard isEnabled else { return }
        notification.notificationOccurred(type)
    }
}
