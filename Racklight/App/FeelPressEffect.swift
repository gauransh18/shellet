import SwiftUI

/// The FEEL press response for the skins' own button styles. Each skin keeps how a
/// press looks (a sink, a keycap pushing down, an invert); this gives every one of
/// them the same depth and timing: down fast under the finger, back up on a spring,
/// and a dim instead of a sink when Reduce Motion is on.
struct FeelPressEffect: ViewModifier {
    let pressed: Bool
    var size: FeelPress.Size = .regular
    /// False when the style already shows the press itself (an invert, a keycap
    /// travel): only the timing applies.
    var sinks = true

    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        let down = pressed && enabled
        let depth = size == .large ? 1 - (1 - Feel.pressScale) / 2 : Feel.pressScale
        content
            .scaleEffect(sinks && down && !reduce ? depth : 1)
            .opacity(sinks && down && reduce ? 0.7 : 1)
            .animation(reduce ? Feel.reduced : (down ? Feel.down : Feel.release), value: down)
    }
}

extension View {
    func feelPressEffect(_ pressed: Bool, size: FeelPress.Size = .regular, sinks: Bool = true) -> some View {
        modifier(FeelPressEffect(pressed: pressed, size: size, sinks: sinks))
    }
}

/// The home grid plays its entrance once per launch, not every time you come back
/// from a remote screen: lists shouldn't stagger in on every visit.
enum HomeReveal {
    @MainActor static var played = false
}
