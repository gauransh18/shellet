import SwiftUI
import UIKit

/// A Mac trackpad on the phone, like Hilium's: no screen under your finger, just the
/// pad. One finger moves the pointer, tap clicks, two-finger tap right-clicks, two
/// fingers scroll or swipe back/forward, three fingers do Mission Control, Spaces,
/// App Exposé and Esc. Hold, then drag, to drag.
final class TrackpadPadView: UIView, UIGestureRecognizerDelegate {
    let session: VNCSession
    /// Called for gestures that send a Mac shortcut, so the SwiftUI side can show it.
    var onGesture: ((MacGesture) -> Void)?

    private lazy var move = UIPanGestureRecognizer(target: self, action: #selector(handleMove(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
    private lazy var twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap))
    private lazy var twoFingerPan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan(_:)))
    private lazy var threeFingerPan = UIPanGestureRecognizer(target: self, action: #selector(handleThreeFingerPan(_:)))
    private lazy var threeFingerDoubleTap = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerDoubleTap))
    private lazy var hold = UILongPressGestureRecognizer(target: self, action: #selector(handleHold(_:)))

    private let feedback = UIImpactFeedbackGenerator(style: .light)
    private var scrollRemainder: CGFloat = 0
    /// Set once a two-finger pan has moved far enough to tell scrolling from swiping.
    private var twoFingerAxis: NSLayoutConstraint.Axis?
    private var holdLast: CGPoint = .zero

    init(session: VNCSession) {
        self.session = session
        super.init(frame: .zero)
        isMultipleTouchEnabled = true

        move.maximumNumberOfTouches = 1
        twoFingerTap.numberOfTouchesRequired = 2
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        threeFingerPan.minimumNumberOfTouches = 3
        threeFingerPan.maximumNumberOfTouches = 3
        threeFingerDoubleTap.numberOfTouchesRequired = 3
        threeFingerDoubleTap.numberOfTapsRequired = 2
        hold.minimumPressDuration = 0.35

        for recognizer in [move, tap, twoFingerTap, twoFingerPan, threeFingerPan, threeFingerDoubleTap, hold] as [UIGestureRecognizer] {
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }
        accessibilityLabel = "Trackpad"
        accessibilityHint = "Move one finger to move the pointer. Use the buttons below for Mission Control and other Mac gestures."
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Pointer

    /// Framebuffer pixels per pad point, with acceleration for fast moves.
    private func gain(for velocity: CGPoint) -> CGFloat {
        let width = max(bounds.width, 1)
        let base = max(session.framebufferSize.width, 1) / width * 0.9
        let speed = hypot(velocity.x, velocity.y)
        return base * (0.6 + min(speed / 900, 2.2))
    }

    @objc private func handleMove(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .changed else { return }
        let translation = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        let g = gain(for: recognizer.velocity(in: self))
        // On a display drawn stretched, rows are stretched too; keep the pointer's
        // speed even in both directions on the real screen.
        session.mouseMove(to: CGPoint(x: session.pointer.x + translation.x * g,
                                      y: session.pointer.y + translation.y * g * session.focusStretch))
    }

    @objc private func handleTap() {
        session.click(.left, at: session.pointer)
    }

    @objc private func handleTwoFingerTap() {
        session.click(.right, at: session.pointer)
    }

    @objc private func handleHold(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began:
            holdLast = recognizer.location(in: self)
            feedback.impactOccurred()
            session.mouseDown(.left, at: session.pointer)
        case .changed:
            let now = recognizer.location(in: self)
            let g = gain(for: .zero)
            session.mouseMove(to: CGPoint(x: session.pointer.x + (now.x - holdLast.x) * g,
                                          y: session.pointer.y + (now.y - holdLast.y) * g * session.focusStretch))
            holdLast = now
        case .ended, .cancelled, .failed:
            session.mouseUp(.left, at: session.pointer)
        default:
            break
        }
    }

    // MARK: Two fingers: scroll, or swipe back/forward

    @objc private func handleTwoFingerPan(_ recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: self)
        switch recognizer.state {
        case .began:
            twoFingerAxis = nil
            scrollRemainder = 0
        case .changed:
            if twoFingerAxis == nil, hypot(translation.x, translation.y) > 12 {
                twoFingerAxis = abs(translation.x) > abs(translation.y) * 1.4 ? .horizontal : .vertical
            }
            guard twoFingerAxis == .vertical else { return }
            recognizer.setTranslation(CGPoint(x: translation.x, y: 0), in: self)
            scrollRemainder += translation.y
            let step: CGFloat = 14
            let steps = Int(scrollRemainder / step)
            if steps != 0 {
                scrollRemainder -= CGFloat(steps) * step
                // Natural scrolling, like a Mac trackpad.
                session.scroll(steps < 0 ? .down : .up, steps: UInt32(abs(steps)), at: session.pointer)
            }
        case .ended:
            if twoFingerAxis == .horizontal, let gesture = MacGesture.twoFingerSwipe(translation.x) {
                fire(gesture)
            }
            twoFingerAxis = nil
        default:
            twoFingerAxis = nil
        }
    }

    // MARK: Three fingers

    @objc private func handleThreeFingerPan(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let t = recognizer.translation(in: self)
        if let gesture = MacGesture.threeFingerSwipe(CGSize(width: t.x, height: t.y)) {
            fire(gesture)
        }
    }

    @objc private func handleThreeFingerDoubleTap() {
        fire(.appExpose)
    }

    private func fire(_ gesture: MacGesture) {
        // The haptic comes from the SwiftUI side when it shows the gesture, once.
        session.perform(gesture)
        onGesture?(gesture)
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
        // A one-finger tap waits for nothing; the three-finger double tap shouldn't be
        // mistaken for a three-finger pan.
        gestureRecognizer === threeFingerPan && other === threeFingerDoubleTap
    }
}

struct TrackpadPadRepresentable: UIViewRepresentable {
    let session: VNCSession
    let onGesture: (MacGesture) -> Void

    func makeUIView(context: Context) -> TrackpadPadView {
        let view = TrackpadPadView(session: session)
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: TrackpadPadView, context: Context) {
        view.onGesture = onGesture
    }
}

/// The pad as it appears under the remote screen: the touch surface, a flash of
/// the Mac gesture you just did, and one-tap buttons for each gesture (handy for
/// VoiceOver, and for anyone who'd rather not use three fingers).
struct TrackpadSurface: View {
    let session: VNCSession

    @Environment(\.skin) private var skin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flash: Flash?

    private struct Flash: Equatable, Identifiable {
        let id = UUID()
        let gesture: MacGesture
    }

    var body: some View {
        let p = skin.palette
        VStack(spacing: 12) {
            ZStack {
                VStack(spacing: 6) {
                    Image(systemName: "rectangle.and.hand.point.up.left")
                        .font(.system(size: 26, weight: .light))
                    Text("Trackpad").font(p.labelFont).textCase(p.uppercaseLabels ? .uppercase : nil)
                    Text("1 finger moves · tap clicks · 2-finger tap right-clicks · hold to drag")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .foregroundStyle(p.secondary.opacity(0.7))
                .allowsHitTesting(false)

                TrackpadPadRepresentable(session: session) { gesture in show(gesture) }

                if let flash {
                    Label(flash.gesture.title, systemImage: flash.gesture.symbol)
                        .font(p.labelFont)
                        .foregroundStyle(p.onAccent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(p.accent, in: Capsule())
                        .id(flash.id)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .paletteCard(p)
            .animation(reduceMotion ? Feel.reduced : Feel.pop, value: flash)

            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(MacGesture.allCases) { gesture in
                        Button {
                            session.perform(gesture)
                            show(gesture)
                        } label: {
                            Label(gesture.title, systemImage: gesture.symbol)
                                .labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(SkinKeyStyle(skin: skin))
                        .accessibilityHint(gesture.hint)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: flash?.id)
    }

    private func show(_ gesture: MacGesture) {
        let next = Flash(gesture: gesture)
        flash = next
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if flash?.id == next.id { flash = nil }
        }
    }
}
