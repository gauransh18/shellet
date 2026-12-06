import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The pad's dotted surface. A soft light sits under each finger and moves with it
/// (dots inside it glow), a click sends a ring of light out through the dots, and
/// holding to drag makes the light bigger. Core Animation only: the lights move at
/// touch rate without redrawing anything.
final class PadGridView: UIView {
    enum Ripple { case click, secondary, gesture }

    var dimColor: UIColor = .gray { didSet { dots.fillColor = dimColor.cgColor } }
    var litColor: UIColor = .systemGreen { didSet { recolorSpots() } }
    var isGridEnabled = true { didSet { isHidden = !isGridEnabled } }

    private let dots = CAShapeLayer()
    private let lit = CALayer()
    private let litMask = CAShapeLayer()
    private var spots: [ObjectIdentifier: CAGradientLayer] = [:]
    private var builtFor: CGSize = .zero
    private var pressed = false
    private static let spacing: CGFloat = 20
    private static let spotSize: CGFloat = 190

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.addSublayer(dots)
        layer.addSublayer(lit)
        lit.mask = litMask
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != builtFor, bounds.width > 0 else { return }
        builtFor = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dots.frame = bounds
        lit.frame = bounds
        litMask.frame = bounds
        dots.path = gridPath(radius: 1.25)
        litMask.path = gridPath(radius: 2.6)
        dots.fillColor = dimColor.cgColor
        CATransaction.commit()
    }

    private func gridPath(radius r: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let s = Self.spacing
        let cols = Int(bounds.width / s), rows = Int(bounds.height / s)
        let x0 = (bounds.width - CGFloat(cols - 1) * s) / 2
        let y0 = (bounds.height - CGFloat(rows - 1) * s) / 2
        for row in 0..<max(rows, 0) {
            for col in 0..<max(cols, 0) {
                path.addEllipse(in: CGRect(x: x0 + CGFloat(col) * s - r, y: y0 + CGFloat(row) * s - r,
                                           width: r * 2, height: r * 2))
            }
        }
        return path
    }

    // MARK: Fingers

    func move(_ id: ObjectIdentifier, to point: CGPoint) {
        guard isGridEnabled else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let spot = spots[id] ?? makeSpot(id)
        spot.position = point
        CATransaction.commit()
    }

    func lift(_ id: ObjectIdentifier) {
        guard let spot = spots.removeValue(forKey: id) else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        CATransaction.setCompletionBlock { spot.removeFromSuperlayer() }
        spot.opacity = 0
        CATransaction.commit()
    }

    func setPressed(_ on: Bool) {
        guard on != pressed else { return }
        pressed = on
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)
        for spot in spots.values { spot.transform = CATransform3DMakeScale(on ? 1.45 : 1, on ? 1.45 : 1, 1) }
        CATransaction.commit()
    }

    private func makeSpot(_ id: ObjectIdentifier) -> CAGradientLayer {
        let spot = CAGradientLayer()
        spot.type = .radial
        spot.startPoint = CGPoint(x: 0.5, y: 0.5)
        spot.endPoint = CGPoint(x: 1, y: 1)
        spot.bounds = CGRect(x: 0, y: 0, width: Self.spotSize, height: Self.spotSize)
        spot.colors = spotColors
        spot.locations = [0, 0.35, 1]
        spot.opacity = 0
        spot.transform = CATransform3DMakeScale(pressed ? 1.45 : 1, pressed ? 1.45 : 1, 1)
        lit.addSublayer(spot)
        spots[id] = spot
        // Fade in (implicit animation outside the caller's no-actions transaction).
        DispatchQueue.main.async {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.12)
            spot.opacity = 1
            CATransaction.commit()
        }
        return spot
    }

    private var spotColors: [CGColor] {
        [litColor.cgColor, litColor.withAlphaComponent(0.7).cgColor, litColor.withAlphaComponent(0).cgColor]
    }

    private func recolorSpots() {
        for spot in spots.values { spot.colors = spotColors }
    }

    // MARK: Ripples

    func ripple(at center: CGPoint, _ kind: Ripple) {
        guard isGridEnabled, !UIAccessibility.isReduceMotionEnabled else { return }
        let radius: CGFloat = kind == .gesture ? max(bounds.width, bounds.height) : 170
        let ring = CAShapeLayer()
        ring.frame = bounds
        ring.path = UIBezierPath(arcCenter: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        ring.fillColor = UIColor.clear.cgColor
        ring.strokeColor = litColor.cgColor
        ring.lineWidth = kind == .gesture ? 60 : 34
        ring.opacity = 0
        // Scale around the click point, not the layer's centre.
        ring.anchorPoint = CGPoint(x: center.x / max(bounds.width, 1), y: center.y / max(bounds.height, 1))
        ring.position = center
        lit.addSublayer(ring)

        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.05
        grow.toValue = 1
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.95, 0.8, 0]
        fade.keyTimes = [0, 0.5, 1]
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = kind == .gesture ? 0.75 : 0.55
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1)
        group.isRemovedOnCompletion = true
        CATransaction.begin()
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        ring.add(group, forKey: "ripple")
        CATransaction.commit()

        if kind == .secondary {
            // A second, later ring so a right click reads as different at a glance.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
                self?.ripple(at: center, .click)
            }
        }
    }
}

/// Watches every finger on the pad without ever taking part in recognition, and
/// moves the grid's lights with them.
private final class TouchObserver: UIGestureRecognizer {
    weak var grid: PadGridView?
    var onFirstTouch: (() -> Void)?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ set: Set<UITouch>, with event: UIEvent) {
        onFirstTouch?()
        onFirstTouch = nil
        update(set)
    }

    override func touchesMoved(_ set: Set<UITouch>, with event: UIEvent) { update(set) }
    override func touchesEnded(_ set: Set<UITouch>, with event: UIEvent) { lift(set, event) }
    override func touchesCancelled(_ set: Set<UITouch>, with event: UIEvent) { lift(set, event) }

    private func update(_ set: Set<UITouch>) {
        guard let grid else { return }
        for touch in set { grid.move(ObjectIdentifier(touch), to: touch.location(in: grid)) }
    }

    private func lift(_ set: Set<UITouch>, _ event: UIEvent) {
        for touch in set { grid?.lift(ObjectIdentifier(touch)) }
        let remaining = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled } ?? []
        if remaining.isEmpty {
            grid?.setPressed(false)
            state = .failed   // resets for the next touch
        }
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}

/// A Mac trackpad on the phone, like Hilium's: no screen under your finger, just the
/// pad. One finger moves the pointer, tap clicks, two-finger tap right-clicks, two
/// fingers scroll or swipe back/forward, three fingers do Mission Control, Spaces,
/// App Exposé and Esc. Hold, then drag, to drag.
final class TrackpadPadView: UIView, UIGestureRecognizerDelegate {
    let session: VNCSession
    let grid = PadGridView()
    /// Called for gestures that send a Mac shortcut, so the SwiftUI side can show it.
    var onGesture: ((MacGesture) -> Void)?
    var onFirstTouch: (() -> Void)? {
        get { observer.onFirstTouch }
        set { observer.onFirstTouch = newValue }
    }
    private let observer = TouchObserver()

    private lazy var move = UIPanGestureRecognizer(target: self, action: #selector(handleMove(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
    private lazy var twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap(_:)))
    private lazy var twoFingerPan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan(_:)))
    private lazy var threeFingerPan = UIPanGestureRecognizer(target: self, action: #selector(handleThreeFingerPan(_:)))
    private lazy var threeFingerDoubleTap = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerDoubleTap))
    private lazy var hold = UILongPressGestureRecognizer(target: self, action: #selector(handleHold(_:)))

    private var scrollRemainder: CGFloat = 0
    /// Scroll steps since the last tick haptic.
    private var scrollTicks = 0
    /// True while the pointer is pressed against an edge, so the bump fires once.
    private var atEdge = false
    /// Set once a two-finger pan has moved far enough to tell scrolling from swiping.
    private var twoFingerAxis: NSLayoutConstraint.Axis?
    private var holdLast: CGPoint = .zero

    init(session: VNCSession) {
        self.session = session
        super.init(frame: .zero)
        grid.frame = bounds
        grid.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(grid)
        observer.grid = grid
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
        observer.delegate = self
        addGestureRecognizer(observer)
        accessibilityLabel = "Trackpad"
        accessibilityHint = "Move one finger to move the pointer. Use the buttons below for Mission Control and other Mac gestures."
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { Haptics.prepare() }
    }

    // MARK: Pointer

    /// Moves the pointer, with a bump the first time it runs into an edge.
    private func movePointer(to requested: CGPoint) {
        let bounds = session.pointerBounds
        let outside = requested.x < bounds.minX || requested.y < bounds.minY
            || requested.x > bounds.maxX - 1 || requested.y > bounds.maxY - 1
        if outside && !atEdge { Haptics.edge() }
        atEdge = outside
        session.mouseMove(to: requested)
    }

    /// Framebuffer pixels per pad point, with acceleration for fast moves.
    private func gain(for velocity: CGPoint) -> CGFloat {
        let width = max(bounds.width, 1)
        let base = max(session.framebufferSize.width, 1) / width * 0.9
        let speed = hypot(velocity.x, velocity.y)
        return base * (0.6 + min(speed / 900, 2.2)) * Preferences.pointerSpeedValue
    }

    @objc private func handleMove(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .changed else { return }
        let translation = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        let g = gain(for: recognizer.velocity(in: self))
        // On a display drawn stretched, rows are stretched too; keep the pointer's
        // speed even in both directions on the real screen.
        movePointer(to: CGPoint(x: session.pointer.x + translation.x * g,
                                y: session.pointer.y + translation.y * g * session.focusStretch))
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        grid.ripple(at: recognizer.location(in: self), .click)
        Haptics.click()
        session.click(.left, at: session.pointer)
    }

    @objc private func handleTwoFingerTap(_ recognizer: UITapGestureRecognizer) {
        grid.ripple(at: recognizer.location(in: self), .secondary)
        Haptics.secondaryClick()
        session.click(.right, at: session.pointer)
    }

    @objc private func handleHold(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began:
            holdLast = recognizer.location(in: self)
            grid.setPressed(true)
            grid.ripple(at: holdLast, .click)
            Haptics.grab()
            session.mouseDown(.left, at: session.pointer)
        case .changed:
            let now = recognizer.location(in: self)
            let g = gain(for: .zero)
            movePointer(to: CGPoint(x: session.pointer.x + (now.x - holdLast.x) * g,
                                    y: session.pointer.y + (now.y - holdLast.y) * g * session.focusStretch))
            holdLast = now
        case .ended, .cancelled, .failed:
            grid.setPressed(false)
            Haptics.drop()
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
                // Natural scrolling (content follows the fingers), like a Mac trackpad.
                let down = (steps < 0) == Preferences.naturalScrollingOn
                session.scroll(down ? .down : .up, steps: UInt32(abs(steps)), at: session.pointer)
                scrollTicks += abs(steps)
                if scrollTicks >= 3 {
                    scrollTicks = 0
                    Haptics.scrollTick()
                }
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
        grid.ripple(at: CGPoint(x: bounds.midX, y: bounds.midY), .gesture)
        Haptics.gesture()
        session.perform(gesture)
        onGesture?(gesture)
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === observer || other === observer
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
        // A one-finger tap waits for nothing; the three-finger double tap shouldn't be
        // mistaken for a three-finger pan.
        gestureRecognizer === threeFingerPan && other === threeFingerDoubleTap
    }
}

struct TrackpadPadRepresentable: UIViewRepresentable {
    let session: VNCSession
    let dimColor: Color
    let litColor: Color
    let gridOn: Bool
    let onFirstTouch: () -> Void
    let onGesture: (MacGesture) -> Void

    func makeUIView(context: Context) -> TrackpadPadView {
        let view = TrackpadPadView(session: session)
        view.onFirstTouch = onFirstTouch
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: TrackpadPadView, context: Context) {
        view.onGesture = onGesture
        view.grid.dimColor = UIColor(dimColor)
        view.grid.litColor = UIColor(litColor)
        view.grid.isGridEnabled = gridOn
    }
}

/// The Trackpad page: the pad (with its reactive grid), optionally the Mac's
/// screen above it, a keyboard key, and one-tap buttons for each Mac gesture
/// (handy for VoiceOver, and for anyone who'd rather not use three fingers).
struct TrackpadSurface: View {
    let session: VNCSession
    @Binding var showsScreen: Bool
    @Binding var keyboardVisible: Bool
    @Binding var showsModifiers: Bool
    var dictating = false
    var onDictate: () -> Void = {}

    @Environment(\.skin) private var skin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Preferences.reactiveGrid) private var gridOn = true
    @State private var hasTouched = false
    @State private var flash: Flash?

    private struct Flash: Equatable, Identifiable {
        let id = UUID()
        let gesture: MacGesture
    }

    var body: some View {
        let p = skin.palette
        VStack(spacing: 10) {
            if showsScreen {
                ScreenPreview(session: session, keyboardVisible: keyboardVisible)
                    .aspectRatio(previewAspect, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 220)
                    .paletteCard(p, fill: .black)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }

            ZStack {
                // Not while connecting: the connecting card sits over this page.
                if !hasTouched, session.phase == .connected {
                    VStack(spacing: 6) {
                        Text("Trackpad").font(p.labelFont).textCase(p.uppercaseLabels ? .uppercase : nil)
                        Text("1 finger moves · tap clicks · 2-finger tap right-clicks · hold to drag · 3 fingers for Mission Control and Spaces")
                            .font(.caption)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    .foregroundStyle(p.secondary.opacity(0.8))
                    .padding(.vertical, 10)
                    .padding(.horizontal, 4)
                    .background(p.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                TrackpadPadRepresentable(session: session,
                                         dimColor: p.secondary.opacity(0.28),
                                         litColor: p.accent,
                                         gridOn: gridOn,
                                         onFirstTouch: { hasTouched = true }) { gesture in show(gesture) }
                    .padding(4)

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
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 6) {
                    // Which display the pointer stays on and the preview shows; only
                    // with the screen showing, where you can see what you're choosing.
                    if showsScreen && session.displays.count > 1 {
                        DisplayMenu(session: session, showsTitle: true)
                    }
                    Button {
                        showsScreen.toggle()
                        Haptics.choice()
                    } label: {
                        Image(systemName: showsScreen ? "eye.slash" : "eye")
                    }
                    .accessibilityLabel(showsScreen ? "Hide screen" : "Show screen")
                }
                .buttonStyle(SkinKeyStyle(skin: skin))
                .padding(10)
            }
            .animation(reduceMotion ? Feel.reduced : Feel.pop, value: flash)
            .animation(Feel.swap, value: hasTouched)

            if showsModifiers {
                ModifierRow(session: session)
                    .transition(.opacity)
            }

            HStack(spacing: 8) {
                Button {
                    Haptics.choice()
                    keyboardVisible.toggle()
                } label: {
                    Image(systemName: keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
                }
                .accessibilityLabel(keyboardVisible ? "Hide keyboard" : "Show keyboard")

                DictateButton(dictating: dictating, action: onDictate)

                ModifierToggle(isOn: $showsModifiers)

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(MacGesture.allCases) { gesture in
                            Button {
                                Haptics.gesture()
                                session.perform(gesture)
                                show(gesture)
                            } label: {
                                Label(gesture.title, systemImage: gesture.symbol)
                                    .labelStyle(.titleAndIcon)
                            }
                            .accessibilityHint(gesture.hint)
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.trailing, 20)
                }
                .scrollIndicators(.hidden)
                // The row scrolls: fade its right edge so a cut-off button reads as "more".
                .mask {
                    HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 28)
                    }
                }
            }
            .buttonStyle(SkinKeyStyle(skin: skin))
        }
        .animation(reduceMotion ? Feel.reduced : Feel.panel, value: showsScreen)
        .animation(reduceMotion ? Feel.reduced : Feel.panel, value: showsModifiers)

    }

    private var previewAspect: CGFloat {
        let r = session.focusRect ?? CGRect(origin: .zero, size: session.framebufferSize)
        guard r.height > 0 else { return 16 / 10 }
        return r.width / (r.height / max(session.focusStretch, 0.01))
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

/// A small live copy of the Mac's screen (or the selected display) above the pad,
/// with the pointer marked. Shares the frames the main screen view gets; costs no
/// extra decoding.
struct ScreenPreview: UIViewRepresentable {
    let session: VNCSession
    let keyboardVisible: Bool

    func makeUIView(context: Context) -> PreviewView {
        PreviewView(session: session)
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        // While typing, the preview zooms to the text, like the Screen page does.
        let typing = keyboardVisible && Preferences.followTypingOn ? session.typingFocus : nil
        view.update(focus: session.focusRect, size: session.framebufferSize, pointer: session.pointer,
                    typing: typing, keyboardUp: keyboardVisible)
    }

    final class PreviewView: UIView {
        private let session: VNCSession
        private let image = CALayer()
        private let dot = CALayer()
        private var focus: CGRect?
        private var size: CGSize = .zero
        private var pointer: CGPoint = .zero
        private var typing: CGRect?
        private var keyboardUp = false
        /// The part of the framebuffer on show, in pixels.
        private var shown: CGRect = .zero

        init(session: VNCSession) {
            self.session = session
            super.init(frame: .zero)
            clipsToBounds = true
            image.contentsGravity = .resize
            image.magnificationFilter = .linear
            layer.addSublayer(image)
            dot.backgroundColor = UIColor.white.cgColor
            dot.borderColor = UIColor.black.cgColor
            dot.borderWidth = 1.5
            dot.bounds = CGRect(x: 0, y: 0, width: 9, height: 9)
            dot.cornerRadius = 4.5
            layer.addSublayer(dot)
            session.renderer.addMirror(image)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        deinit { session.renderer.removeMirror(image) }

        func update(focus: CGRect?, size: CGSize, pointer: CGPoint, typing: CGRect?, keyboardUp: Bool) {
            let zoomChanged = typing != self.typing || keyboardUp != self.keyboardUp || focus != self.focus
            self.focus = focus
            self.size = size
            self.pointer = pointer
            self.typing = typing
            self.keyboardUp = keyboardUp
            if zoomChanged { animateNextLayout = true }
            setNeedsLayout()
        }

        private var animateNextLayout = false

        /// What to show: the selected display (or everything), or, while typing, a
        /// window around the text, sized so it's readable in the preview.
        private func region() -> CGRect {
            let base = focus ?? CGRect(origin: .zero, size: size)
            guard keyboardUp, bounds.width > 0, bounds.height > 0 else { return base }
            // Where to look: the text being typed, else where you last clicked.
            let target = typing ?? CGRect(x: pointer.x - 150, y: pointer.y - 20, width: 300, height: 40)
            let aspect = bounds.height / bounds.width
            // Text about 16 pt tall in the preview, and at least the line's width.
            var width = max(target.height * bounds.height / 16 / aspect, target.width * 1.3, 500)
            width = min(width, base.width)
            let height = min(width * aspect, base.height)
            width = height / aspect
            var rect = CGRect(x: target.midX - width / 2, y: target.midY - height / 2, width: width, height: height)
            rect.origin.x = min(max(rect.minX, base.minX), base.maxX - rect.width)
            rect.origin.y = min(max(rect.minY, base.minY), base.maxY - rect.height)
            return rect
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            image.frame = bounds
            CATransaction.commit()
            guard size.width > 0, size.height > 0 else { return }
            shown = region()
            // Zooming in or out glides; following the pointer doesn't.
            CATransaction.begin()
            if animateNextLayout && !UIAccessibility.isReduceMotionEnabled {
                CATransaction.setAnimationDuration(0.3)
                CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0, 0, 1))
            } else {
                CATransaction.setDisableActions(true)
            }
            animateNextLayout = false
            image.contentsRect = CGRect(x: shown.minX / size.width, y: shown.minY / size.height,
                                        width: shown.width / size.width, height: shown.height / size.height)
            CATransaction.commit()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let x = (pointer.x - shown.minX) / shown.width * bounds.width
            let y = (pointer.y - shown.minY) / shown.height * bounds.height
            dot.position = CGPoint(x: x, y: y)
            dot.isHidden = !bounds.contains(dot.position)
            CATransaction.commit()
        }
    }
}
