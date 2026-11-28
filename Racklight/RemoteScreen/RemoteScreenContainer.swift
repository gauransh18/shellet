import RoyalVNCKit
import UIKit

enum InputMode: String, CaseIterable, Identifiable {
    /// Tap where you want to click; one finger pans the zoomed screen.
    case touch
    /// The screen is a trackpad: one finger moves a cursor, tap clicks at the cursor.
    case trackpad
    /// The screen shrinks to the top and a full Mac trackpad sits below it, with
    /// three-finger gestures (Mission Control, Spaces, App Exposé, Esc).
    case pad

    var id: String { rawValue }

    var label: String {
        switch self {
        case .touch: "Touch"
        case .trackpad: "Trackpad"
        case .pad: "Pad"
        }
    }

    /// What the input menu calls each mode.
    var menuTitle: String {
        switch self {
        case .touch: "Touch the screen"
        case .trackpad: "Trackpad on the screen"
        case .pad: "Trackpad only"
        }
    }

    var symbol: String {
        switch self {
        case .touch: "hand.point.up.left"
        case .trackpad: "cursorarrow.motionlines"
        case .pad: "rectangle.bottomhalf.inset.filled"
        }
    }

    var next: InputMode {
        switch self {
        case .touch: .trackpad
        case .trackpad: .pad
        case .pad: .touch
        }
    }
}

/// Hosts the framebuffer inside a zoomable scroll view and turns gestures into VNC input.
///
/// Gestures (both modes):
/// - pinch: zoom (1x–5x)
/// - two-finger tap: right click
/// - two-finger drag: scroll wheel
/// - long press, then drag: left-button drag
/// Touch mode: tap clicks under the finger, one finger pans when zoomed.
/// Trackpad mode: one finger moves the cursor, tap clicks at the cursor.
final class RemoteScreenContainer: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    let session: VNCSession
    let scrollView = UIScrollView()
    let framebufferView = FramebufferView()
    private let cursorView = UIImageView()

    /// One display shown on its own, in framebuffer pixels; nil shows everything.
    var focusRect: CGRect? {
        didSet {
            guard oldValue != focusRect else { return }
            scrollView.setZoomScale(1, animated: false)
            lastFittedFocus = nil
            setNeedsLayout()
        }
    }
    /// How much taller than real the focused display is drawn; it's squashed back.
    var focusStretch: CGFloat = 1 {
        didSet { if oldValue != focusStretch { setNeedsLayout() } }
    }
    private var lastFittedFocus: CGRect?
    private let focusMask = CALayer()

    var mode: InputMode = .touch {
        didSet { if oldValue != mode { applyMode() } }
    }

    private var framebufferSize: CGSize = .zero
    private var scrollRemainder = CGPoint.zero
    private var lastLongPressPoint = CGPoint.zero

    // Zoom lens: a magnified circle above the pointer while you steer it.
    private let lensView = UIView()
    private let lensImage = CALayer()
    private let lensCrosshair = CAShapeLayer()
    private var lensHide: DispatchWorkItem?
    private static let lensDiameter: CGFloat = 132

    // Follow typing: zoom to where the text is changing while the keyboard is up.
    private var keyboardHeight: CGFloat = 0
    private var keyboardShown = false
    private var autoZoomed = false
    /// Where typing was last seen, in framebuffer pixels.
    var typingFocus: CGRect? {
        didSet { if oldValue != typingFocus, let typingFocus { followTyping(typingFocus) } }
    }

    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
    private lazy var twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap(_:)))
    private lazy var twoFingerPan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan(_:)))
    private lazy var trackpadPan = UIPanGestureRecognizer(target: self, action: #selector(handleTrackpadPan(_:)))
    private lazy var longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))

    init(session: VNCSession) {
        self.session = session
        super.init(frame: .zero)

        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 8
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.panGestureRecognizer.maximumNumberOfTouches = 1
        addSubview(scrollView)

        scrollView.addSubview(framebufferView)

        cursorView.isUserInteractionEnabled = false
        cursorView.contentMode = .scaleToFill
        framebufferView.addSubview(cursorView)

        twoFingerTap.numberOfTouchesRequired = 2
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        trackpadPan.maximumNumberOfTouches = 1
        longPress.minimumPressDuration = 0.3

        for recognizer in [tap, twoFingerTap, twoFingerPan, trackpadPan, longPress] as [UIGestureRecognizer] {
            recognizer.delegate = self
            scrollView.addGestureRecognizer(recognizer)
        }

        framebufferView.onText = { [weak session] text in session?.type(text) }
        framebufferView.onKeys = { [weak session] keys in session?.press(keys) }
        framebufferView.onKeyDown = { [weak session] key in session?.keyDown(key) }
        framebufferView.onKeyUp = { [weak session] key in session?.keyUp(key) }

        session.renderer.layer = framebufferView.layer
        setUpLens()
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanged(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        applyMode()
    }

    deinit {
        session.renderer.removeMirror(lensImage)
    }

    // MARK: Zoom lens

    private func setUpLens() {
        let d = Self.lensDiameter
        lensView.frame = CGRect(x: 0, y: 0, width: d, height: d)
        lensView.layer.cornerRadius = d / 2
        lensView.layer.masksToBounds = true
        lensView.layer.borderWidth = 2
        lensView.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
        lensView.backgroundColor = .black
        lensView.isUserInteractionEnabled = false
        lensView.alpha = 0
        lensImage.frame = lensView.bounds
        lensImage.contentsGravity = .resize
        lensImage.magnificationFilter = .linear
        lensView.layer.addSublayer(lensImage)
        let cross = UIBezierPath()
        cross.move(to: CGPoint(x: d / 2 - 7, y: d / 2)); cross.addLine(to: CGPoint(x: d / 2 + 7, y: d / 2))
        cross.move(to: CGPoint(x: d / 2, y: d / 2 - 7)); cross.addLine(to: CGPoint(x: d / 2, y: d / 2 + 7))
        lensCrosshair.path = cross.cgPath
        lensCrosshair.strokeColor = UIColor.systemRed.cgColor
        lensCrosshair.lineWidth = 1.5
        lensView.layer.addSublayer(lensCrosshair)
        addSubview(lensView)
        session.renderer.addMirror(lensImage)
    }

    /// Shows the lens over the pointer, magnifying what's under it.
    private func showLens() {
        guard Preferences.zoomLensOn, framebufferSize.width > 0 else { return }
        lensHide?.cancel()
        let pointer = session.pointer
        let local = framebufferView.convert(CGPoint(x: pointer.x / pixelsPerPoint, y: pointer.y / pixelsPerPointY), to: self)
        let d = Self.lensDiameter
        // Above the pointer so the finger never covers it; below it near the top edge.
        var center = CGPoint(x: local.x, y: local.y - d * 0.75)
        if center.y - d / 2 < safeAreaInsets.top + 60 { center.y = local.y + d * 0.75 }
        center.x = min(max(center.x, d / 2 + 6), bounds.width - d / 2 - 6)

        let magnification = Preferences.lensMagnificationValue
        let widthPx = d / scrollView.zoomScale * pixelsPerPoint / magnification
        let heightPx = d / scrollView.zoomScale * pixelsPerPointY / magnification
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lensView.center = center
        lensImage.contentsRect = CGRect(x: (pointer.x - widthPx / 2) / framebufferSize.width,
                                        y: (pointer.y - heightPx / 2) / framebufferSize.height,
                                        width: widthPx / framebufferSize.width,
                                        height: heightPx / framebufferSize.height)
        CATransaction.commit()
        if lensView.alpha < 1 {
            bringSubviewToFront(lensView)
            UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
                self.lensView.alpha = 1
                self.lensView.transform = .identity
            }
        }
    }

    private func hideLens(after delay: TimeInterval = 0.5) {
        lensHide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.12, delay: 0, options: [.beginFromCurrentState, .curveEaseIn]) {
                self?.lensView.alpha = 0
            }
        }
        lensHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: Follow typing

    @objc private func keyboardChanged(_ note: Notification) {
        guard let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let window else { return }
        let local = convert(end, from: window.screen.coordinateSpace)
        keyboardHeight = max(0, bounds.maxY - local.minY)
        let shown = keyboardHeight > 40
        defer { keyboardShown = shown }
        if shown && !keyboardShown {
            // Start where you last clicked: that's usually the field you're typing in.
            let p = session.pointer
            followTyping(CGRect(x: p.x - 150, y: p.y - 20, width: 300, height: 40))
        } else if !shown && keyboardShown && autoZoomed {
            autoZoomed = false
            UIView.animate(springDuration: 0.35, bounce: 0) { self.scrollView.zoomScale = 1 }
        }
    }

    /// Zooms so the line being typed is readable and sits above the keyboard.
    private func followTyping(_ rect: CGRect) {
        guard Preferences.followTypingOn, keyboardHeight > 40, mode != .pad,
              framebufferSize.width > 0, bounds.height > 0 else { return }
        let rectPts = CGRect(x: rect.minX / pixelsPerPoint, y: rect.minY / pixelsPerPointY,
                             width: rect.width / pixelsPerPoint, height: rect.height / pixelsPerPointY)
        let visibleHeight = bounds.height - keyboardHeight
        let target = CGPoint(x: bounds.width / 2, y: max(visibleHeight * 0.55, 80))

        // Text about 22 pt tall on the phone, within the zoom limits.
        let wanted = min(max(22 / max(rectPts.height, 2), 1.5), scrollView.maximumZoomScale)
        let zoom = scrollView.zoomScale >= wanted * 0.85 ? scrollView.zoomScale : wanted

        // Already comfortably in view at a readable size: don't chase every letter.
        let current = framebufferView.convert(rectPts, to: self)
        let comfortable = CGRect(x: bounds.width * 0.1, y: 60, width: bounds.width * 0.8, height: max(visibleHeight - 100, 40))
        if abs(zoom - scrollView.zoomScale) < 0.01, comfortable.contains(current) { return }

        autoZoomed = true
        let center = CGPoint(x: rectPts.midX, y: rectPts.midY)
        UIView.animate(springDuration: 0.35, bounce: 0) {
            self.scrollView.zoomScale = zoom
            self.scrollView.contentOffset = CGPoint(x: center.x * zoom - target.x, y: center.y * zoom - target.y)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Updates from SwiftUI

    func update(framebufferSize: CGSize, cursor: CGImage?, hotspot: CGPoint, pointer: CGPoint) {
        if framebufferSize != self.framebufferSize {
            self.framebufferSize = framebufferSize
            setNeedsLayout()
        }
        // Servers that send a cursor shape expect the client to draw it. Servers that
        // don't (e.g. this TigerVNC) paint it into the framebuffer, so we draw nothing.
        cursorView.image = cursor.map { UIImage(cgImage: $0) }
        cursorView.isHidden = framebufferSize == .zero || cursor == nil
        cursorHotspot = cursor == nil ? .zero : hotspot
        positionCursor(at: pointer)
    }

    func setKeyboardVisible(_ visible: Bool) {
        if visible, !framebufferView.isFirstResponder {
            framebufferView.becomeFirstResponder()
        } else if !visible, framebufferView.isFirstResponder {
            framebufferView.resignFirstResponder()
        }
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds

        guard framebufferSize.width > 0, framebufferSize.height > 0, bounds.width > 0 else { return }

        // Fit the selected display (or the whole framebuffer) to the view; the rest
        // of the framebuffer hangs off the edges and is masked out.
        // A stretched display is squashed back to its real shape: vertically the
        // framebuffer is drawn `stretch` times smaller than horizontally.
        let target = visibleRect
        let stretch = focusRect == nil ? 1 : max(focusStretch, 0.01)
        let fit = min(bounds.width / target.width, bounds.height / (target.height / stretch))
        let fitted = CGSize(width: (framebufferSize.width * fit).rounded(),
                            height: (framebufferSize.height * fit / stretch).rounded())

        if framebufferView.bounds.size != fitted {
            let zoom = scrollView.zoomScale
            scrollView.zoomScale = 1
            framebufferView.frame = CGRect(origin: .zero, size: fitted)
            scrollView.contentSize = fitted
            scrollView.zoomScale = zoom
        }
        applyFocusMask()
        centerContent()
        if lastFittedFocus != focusRect {
            lastFittedFocus = focusRect
            scrollToFocus()
        }
        positionCursor(at: session.pointer)
    }

    /// The part of the framebuffer on show, in framebuffer pixels.
    private var visibleRect: CGRect {
        let all = CGRect(origin: .zero, size: framebufferSize)
        guard let focusRect, all.intersects(focusRect) else { return all }
        return focusRect.intersection(all)
    }

    /// The visible part in the framebuffer view's own (unzoomed) points.
    private var visiblePoints: CGRect {
        let r = visibleRect
        return CGRect(x: r.minX / pixelsPerPoint, y: r.minY / pixelsPerPointY,
                      width: r.width / pixelsPerPoint, height: r.height / pixelsPerPointY)
    }

    private func applyFocusMask() {
        if focusRect == nil {
            framebufferView.layer.mask = nil
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            focusMask.backgroundColor = UIColor.black.cgColor
            focusMask.frame = visiblePoints
            framebufferView.layer.mask = focusMask
            CATransaction.commit()
        }
    }

    /// Insets that centre the visible part and stop scrolling at its edges, so a
    /// selected display behaves like the whole screen.
    private func centerContent() {
        let zoom = scrollView.zoomScale
        let visible = visiblePoints
        let shown = CGRect(x: visible.minX * zoom, y: visible.minY * zoom,
                           width: visible.width * zoom, height: visible.height * zoom)
        let content = framebufferView.frame.size
        let padX = max((scrollView.bounds.width - shown.width) / 2, 0)
        let padY = max((scrollView.bounds.height - shown.height) / 2, 0)
        scrollView.contentInset = UIEdgeInsets(top: padY - shown.minY,
                                               left: padX - shown.minX,
                                               bottom: padY - (content.height - shown.maxY),
                                               right: padX - (content.width - shown.maxX))
    }

    private func scrollToFocus() {
        let inset = scrollView.contentInset
        scrollView.setContentOffset(CGPoint(x: -inset.left, y: -inset.top), animated: false)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { framebufferView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerContent() }

    // MARK: Coordinates

    /// Framebuffer pixels per point of the (unzoomed) framebuffer view, across.
    private var pixelsPerPoint: CGFloat {
        guard framebufferView.bounds.width > 0 else { return 1 }
        return framebufferSize.width / framebufferView.bounds.width
    }

    /// The same, down. Differs from across when a stretched display is squashed back.
    private var pixelsPerPointY: CGFloat {
        guard framebufferView.bounds.height > 0 else { return pixelsPerPoint }
        return framebufferSize.height / framebufferView.bounds.height
    }

    private func framebufferPoint(for recognizer: UIGestureRecognizer) -> CGPoint {
        let local = recognizer.location(in: framebufferView)
        return CGPoint(x: local.x * pixelsPerPoint, y: local.y * pixelsPerPointY)
    }

    private var cursorHotspot: CGPoint = .zero

    private func positionCursor(at pixel: CGPoint) {
        guard let image = cursorView.image, pixelsPerPoint > 0 else { return }
        // Server cursors are in framebuffer pixels; scale them like the framebuffer.
        let scale = 1 / pixelsPerPoint
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: pixel.x / pixelsPerPoint - cursorHotspot.x * scale,
                             y: pixel.y / pixelsPerPointY - cursorHotspot.y * scale)
        cursorView.frame = CGRect(origin: origin, size: size)
    }

    // MARK: Mode

    private func applyMode() {
        // In pad mode the pad below takes all input; the screen only pans and zooms.
        let screenTakesInput = mode != .pad
        for recognizer in [tap, twoFingerTap, twoFingerPan, longPress] as [UIGestureRecognizer] {
            recognizer.isEnabled = screenTakesInput
        }
        scrollView.panGestureRecognizer.isEnabled = mode == .touch || mode == .pad
        trackpadPan.isEnabled = mode == .trackpad
    }

    // MARK: Gestures

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        let point = mode == .touch ? framebufferPoint(for: recognizer) : session.pointer
        Haptics.click()
        session.click(.left, at: point)
    }

    @objc private func handleTwoFingerTap(_ recognizer: UITapGestureRecognizer) {
        let point = mode == .touch ? framebufferPoint(for: recognizer) : session.pointer
        Haptics.secondaryClick()
        session.click(.right, at: point)
    }

    @objc private func handleTwoFingerPan(_ recognizer: UIPanGestureRecognizer) {
        if recognizer.state == .began { scrollRemainder = .zero }
        guard recognizer.state == .changed else { return }

        let translation = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        scrollRemainder.x += translation.x
        scrollRemainder.y += translation.y

        let stepPoints: CGFloat = 14
        let point = mode == .touch ? framebufferPoint(for: recognizer) : session.pointer

        let vertical = Int(scrollRemainder.y / stepPoints)
        if vertical != 0 {
            scrollRemainder.y -= CGFloat(vertical) * stepPoints
            // Natural scrolling: finger up => content up => wheel down.
            let down = (vertical < 0) == Preferences.naturalScrollingOn
            session.scroll(down ? .down : .up, steps: UInt32(abs(vertical)), at: point)
            Haptics.scrollTick()
        }
        let horizontal = Int(scrollRemainder.x / stepPoints)
        if horizontal != 0 {
            scrollRemainder.x -= CGFloat(horizontal) * stepPoints
            session.scroll(horizontal < 0 ? .right : .left, steps: UInt32(abs(horizontal)), at: point)
        }
    }

    @objc private func handleTrackpadPan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .ended, .cancelled, .failed: hideLens()
        default: break
        }
        guard recognizer.state == .changed else { return }
        let translation = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)

        // Pointer acceleration: faster swipes travel further.
        let speed = hypot(recognizer.velocity(in: self).x, recognizer.velocity(in: self).y)
        let gain = (1 + min(speed / 900, 2.5)) / scrollView.zoomScale * Preferences.pointerSpeedValue
        let next = CGPoint(x: session.pointer.x + translation.x * gain * pixelsPerPoint,
                           y: session.pointer.y + translation.y * gain * pixelsPerPointY)
        session.mouseMove(to: next)
        positionCursor(at: session.pointer)
        keepCursorVisible()
        showLens()
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began:
            lastLongPressPoint = recognizer.location(in: self)
            let point = mode == .touch ? framebufferPoint(for: recognizer) : session.pointer
            Haptics.grab()
            session.mouseDown(.left, at: point)
        case .changed:
            let point: CGPoint
            if mode == .touch {
                point = framebufferPoint(for: recognizer)
            } else {
                let now = recognizer.location(in: self)
                let zoom = scrollView.zoomScale
                point = CGPoint(x: session.pointer.x + (now.x - lastLongPressPoint.x) * pixelsPerPoint / zoom,
                                y: session.pointer.y + (now.y - lastLongPressPoint.y) * pixelsPerPointY / zoom)
                lastLongPressPoint = now
            }
            session.mouseMove(to: point)
            positionCursor(at: session.pointer)
            showLens()
        case .ended, .cancelled, .failed:
            hideLens(after: 0.2)
            Haptics.drop()
            session.mouseUp(.left, at: session.pointer)
        default:
            break
        }
    }

    private func keepCursorVisible() {
        guard scrollView.zoomScale > 1.01 else { return }
        let rect = cursorView.convert(cursorView.bounds, to: scrollView).insetBy(dx: -40, dy: -40)
        scrollView.scrollRectToVisible(rect, animated: false)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // Two-finger scroll and pinch-zoom may run together.
        let pair: Set<ObjectIdentifier> = [ObjectIdentifier(gestureRecognizer), ObjectIdentifier(other)]
        let pinch = scrollView.pinchGestureRecognizer.map(ObjectIdentifier.init)
        return pinch.map { pair.contains($0) } == true && pair.contains(ObjectIdentifier(twoFingerPan))
    }
}
