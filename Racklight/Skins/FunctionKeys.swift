import SwiftUI

/// The fn key, as on a Mac keyboard: tap it for one function key, double-tap to keep
/// the function keys up until you tap it again. The same rule as the modifier keys.
struct FnLatch: Equatable {
    enum State: Equatable { case off, once, locked }

    private(set) var state: State = .off
    private var lastTap: Date?

    var isOn: Bool { state != .off }

    mutating func tap() {
        let now = Date()
        let quick = lastTap.map { now.timeIntervalSince($0) < 0.35 } ?? false
        lastTap = now
        switch state {
        case .off: state = .once
        case .once: state = quick ? .locked : .off
        case .locked: state = .off
        }
    }

    /// A function key was pressed: a single-use fn lets go.
    mutating func used() {
        if state == .once { state = .off }
    }

    mutating func reset() { state = .off }
}

/// Two faces of a key row, turned over like a split-flap board: the front rolls
/// away from you and the back comes up from below. A crossfade with Reduce Motion.
struct FlipStack<Front: View, Back: View>: View {
    let flipped: Bool
    @ViewBuilder var front: Front
    @ViewBuilder var back: Back

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if flipped {
                back.transition(reduceMotion ? .opacity : .flap(from: -90, to: 90))
            } else {
                front.transition(reduceMotion ? .opacity : .flap(from: 90, to: -90))
            }
        }
        .animation(reduceMotion ? Feel.reduced : Feel.pop, value: flipped)
    }
}

private struct Flap: ViewModifier {
    let angle: Double

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .opacity(1 - min(abs(angle) / 90, 1))
    }
}

private extension AnyTransition {
    /// Arrives turned `from` degrees, leaves turned `to` degrees, about the row's
    /// horizontal middle.
    static func flap(from: Double, to: Double) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(active: Flap(angle: from), identity: Flap(angle: 0)),
            removal: .modifier(active: Flap(angle: to), identity: Flap(angle: 0))
        )
    }
}

/// F1 to F12.
enum FunctionKey: Int, CaseIterable, Identifiable {
    case f1 = 1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12

    var id: Int { rawValue }
    var title: String { "F\(rawValue)" }
}
