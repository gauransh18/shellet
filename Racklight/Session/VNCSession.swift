import Foundation
import os
import Observation
import QuartzCore
import RoyalVNCKit
import UIKit

/// What the user typed on the connect screen. The password is never persisted.
struct ConnectionConfig: Equatable {
    var host: String
    var port: UInt16
    var username: String
    var password: String
    /// Shown while connecting, e.g. "Studio Mac mini".
    var displayName: String = ""
    var machineID: UUID?
}

/// Owns one VNC connection: lifecycle, credentials, rendering hand-off, input and stats.
@MainActor
@Observable
final class VNCSession {
    enum Phase: Equatable {
        case idle
        case connecting
        case connected
        /// The app went to the background mid-session. The connection is closed (iOS
        /// would cut it anyway), and coming back reconnects after Face ID.
        case paused
        case disconnected(String?)
    }

    private(set) var phase: Phase = .idle
    /// Name and saved-machine ID of the current or last connection.
    private(set) var machineName = ""
    private(set) var machineID: UUID?
    private(set) var framebufferSize: CGSize = .zero
    private(set) var cursorImage: CGImage?
    private(set) var cursorHotspot: CGPoint = .zero
    /// Last pointer position sent to the server, in framebuffer pixels.
    private(set) var pointer: CGPoint = .zero
    /// Each of the Mac's displays inside the framebuffer, in framebuffer pixels.
    private(set) var displays: [DisplayLayout.Display] = []
    /// The display shown on its own; nil shows them all.
    var selectedDisplay: Int? {
        didSet {
            if let index = selectedDisplay, !displays.indices.contains(index) { selectedDisplay = nil }
        }
    }

    /// The selected display's rectangle, if one is selected.
    var focusRect: CGRect? { focusedDisplay?.frame }

    /// How stretched the selected display is drawn (1 = not), so it can be shown
    /// in its real shape and input mapped back.
    var focusStretch: CGFloat { focusedDisplay?.verticalStretch ?? 1 }

    private var focusedDisplay: DisplayLayout.Display? {
        selectedDisplay.flatMap { displays.indices.contains($0) ? displays[$0] : nil }
    }

    let stats = SessionStats()

    var renderPath: FrameRenderer.Path = .direct {
        didSet { renderer.path = renderPath }
    }

    @ObservationIgnored let renderer = FrameRenderer()
    @ObservationIgnored private var connection: VNCConnection?
    @ObservationIgnored private var bridge: DelegateBridge?
    @ObservationIgnored private var connectStartedAt: CFTimeInterval = 0
    /// Gives up on a connection that never gets going (an address that doesn't
    /// route, a network that changed mid-dial), so it can't hang forever.
    @ObservationIgnored private var connectWatchdog: Task<Void, Never>?
    @ObservationIgnored private var timedOut = false
    @ObservationIgnored private var sawFirstFrame = false
    @ObservationIgnored private var pendingInputAt: CFTimeInterval?
    @ObservationIgnored private var pressedButtons = Set<Int>()
    /// When the last key was sent, to spot the screen change it causes.
    @ObservationIgnored private var lastKeyAt: CFTimeInterval = 0
    /// Where typing is happening on the Mac, in framebuffer pixels: the small area
    /// that changed right after a key press (the text and caret). Updated as you type.
    private(set) var typingFocus: CGRect?
    @ObservationIgnored fileprivate weak var framebuffer: VNCFramebuffer?
    @ObservationIgnored private var displayScan: Task<Void, Never>?
    /// Account for Remote Login during this session (Controls page). Memory only,
    /// cleared when the session ends.
    /// Remote Login for this session's Mac: the address the screen was reached on
    /// (home or Tailscale) and the account.
    @ObservationIgnored private(set) var controlCredentials: (host: String, username: String, password: String)?

    func setControlCredentials(host: String, username: String, password: String) {
        controlCredentials = (host, username, password)
    }

    /// The Mac's saved display arrangements, read over Remote Login, if available.
    @ObservationIgnored private var arrangements: [[DisplayLayout.Arranged]] = []
    /// The current connection's settings, kept to resume after the app was in the background.
    @ObservationIgnored private var lastConfig: ConnectionConfig?
    /// What to reconnect with when the app comes back: memory only, dropped once used.
    @ObservationIgnored private var resumeConfig: ConnectionConfig?
    @ObservationIgnored private var resumeControl: (host: String, username: String, password: String)?
    @ObservationIgnored private var arrangementFetch: Task<Void, Never>?

    init() {
        stats.renderer = renderer
        renderer.onFramePresented = { [weak self] renderMs in
            self?.framePresented(renderMs: renderMs)
        }
    }

    // MARK: Lifecycle

    func connect(_ config: ConnectionConfig) {
        guard connection == nil else { return }

        let settings = VNCConnection.Settings(
            isDebugLoggingEnabled: false,
            hostname: config.host,
            port: config.port,
            isShared: true,
            isScalingEnabled: true,
            useDisplayLink: false,
            // .none makes RoyalVNCKit drop every key and pointer event.
            inputMode: .forwardKeyboardShortcutsEvenIfInUseLocally,
            isClipboardRedirectionEnabled: false,
            colorDepth: .depth24Bit,
            frameEncodings: .default
        )

        let bridge = DelegateBridge(session: self,
                                    username: config.username,
                                    password: config.password,
                                    renderer: renderer)
        let connection = VNCConnection(settings: settings)
        connection.delegate = bridge

        self.bridge = bridge
        self.connection = connection
        lastConfig = config
        machineName = config.displayName.isEmpty ? config.host : config.displayName
        machineID = config.machineID
        stats.reset()
        sawFirstFrame = false
        framebufferSize = .zero
        cursorImage = nil
        displays = []
        selectedDisplay = nil
        arrangements = []
        arrangementFetch?.cancel()
        arrangementFetch = nil
        connectStartedAt = CACurrentMediaTime()
        phase = .connecting
        stats.start()
        renderer.start()

        connection.connect()

        timedOut = false
        connectWatchdog?.cancel()
        connectWatchdog = Task { [weak self, weak connection] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self, let connection, self.connection === connection,
                  self.phase == .connecting else { return }
            self.timedOut = true
            connection.disconnect()
            // If the library is stuck before it has a socket, it may never report back.
            try? await Task.sleep(for: .seconds(3))
            if self.connection === connection, self.phase == .connecting {
                self.tearDown(message: self.timeoutMessage)
            }
        }
    }

    private var timeoutMessage: String {
        "Couldn't reach \(machineName). Check it's awake, and if you're away from home, that Tailscale is on on this iPhone and the Mac."
    }

    /// Reads the Mac's display arrangement over Remote Login (same account as the
    /// screen), so each display can be shown on its own exactly. Quietly does nothing
    /// if Remote Login is off; the picture-based guess is used then.
    func fetchDisplayArrangement(host: String, username: String, password: String, machineID: UUID) {
        guard !username.isEmpty, !password.isEmpty else { return }
        arrangementFetch?.cancel()
        arrangementFetch = Task { [weak self] in
            guard let link = try? await SSHMacLink.connect(host: host, username: username,
                                                          password: password, machineID: machineID) else { return }
            let json = try? await link.run(DisplayLayout.arrangementCommand)
            await link.close()
            guard !Task.isCancelled, let self, let json else { return }
            let parsed = DisplayLayout.parseArrangements(json)
            guard !parsed.isEmpty else { return }
            self.arrangements = parsed
            if self.framebuffer != nil { self.scanDisplays() }
        }
    }

    func disconnect() {
        if phase == .paused {
            resumeConfig = nil
            resumeControl = nil
            phase = .disconnected(nil)
            return
        }
        connection?.disconnect()
    }

    // MARK: Background

    /// The app is going to the background. iOS cuts network connections soon after,
    /// which would come back as "couldn't reach". Close the session cleanly instead
    /// and remember how to reopen it.
    func pause() {
        guard phase == .connected || phase == .connecting, let config = lastConfig else { return }
        resumeConfig = config
        resumeControl = controlCredentials
        let closing = connection
        // Its last callbacks would report the closing as an error; nobody's listening now.
        closing?.delegate = nil
        cleanUp()
        phase = .paused
        closing?.disconnect()
    }

    /// The app is back. Reconnects to the same computer once the device owner confirms
    /// with Face ID (or the passcode); if they don't, back to the list without an error.
    func resume() async {
        guard phase == .paused, let config = resumeConfig else { return }
        let control = resumeControl
        let confirmed = await CredentialVault.authenticateOwner(reason: "Resume your session with \(machineName).")
        guard phase == .paused else { return } // closed while Face ID was up
        resumeConfig = nil
        resumeControl = nil
        guard confirmed else {
            phase = .idle
            return
        }
        connect(config)
        if let control {
            setControlCredentials(host: control.host, username: control.username, password: control.password)
            if let id = config.machineID {
                fetchDisplayArrangement(host: control.host, username: control.username,
                                        password: control.password, machineID: id)
            }
        }
    }

    /// Clears a connection error once the user has seen it.
    func dismissError() {
        if case .disconnected = phase { phase = .idle }
    }

    /// The error from the last connection attempt, if it failed.
    var lastError: String? {
        if case .disconnected(let message) = phase { return message }
        return nil
    }

    // MARK: Callbacks from DelegateBridge (already hopped to main)

    fileprivate func stateChanged(_ state: VNCConnection.ConnectionState) {
        switch state.status {
        case .connecting:
            phase = .connecting
        case .connected:
            connectWatchdog?.cancel()
            phase = .connected
            stats.connectMs = (CACurrentMediaTime() - connectStartedAt) * 1000
        case .disconnecting:
            break
        case .disconnected:
            let message = timedOut ? timeoutMessage : state.error.flatMap(userMessage(for:))
            tearDown(message: message)
        @unknown default:
            break
        }
    }

    /// Ends the session and shows `message` (nil for a normal disconnect).
    private func tearDown(message: String?) {
        cleanUp()
        lastConfig = nil
        phase = .disconnected(message)
    }

    /// Lets go of the connection and everything that belongs to it.
    private func cleanUp() {
        connectWatchdog?.cancel()
        timedOut = false
        connection?.delegate = nil
        connection = nil
        bridge = nil
        displayScan?.cancel()
        arrangementFetch?.cancel()
        framebuffer = nil
        controlCredentials = nil
        typingFocus = nil
        heldModifiers = [:]
        renderer.reset()
        stats.stop()
    }

    /// Plain-language error for the connect screen; nil for a normal disconnect.
    private func userMessage(for error: Error) -> String? {
        guard let vncError = error as? VNCError else { return error.localizedDescription }
        switch vncError {
        case .authentication:
            return "\(machineName) didn't accept that account name or password."
        case .connection(let reason):
            if case .cancelled = reason { return nil }
            return "Couldn't reach \(machineName). Check that it's on, on this network, and that Screen Sharing or its VNC server is turned on."
        case .protocol:
            return "\(machineName) answered in a way Shellet doesn't understand. (\(vncError.localizedDescription))"
        @unknown default:
            return vncError.localizedDescription
        }
    }

    fileprivate func authRequested(_ type: VNCAuthenticationType) {
        stats.authAskedMs = (CACurrentMediaTime() - connectStartedAt) * 1000
        switch type {
        case .vnc: stats.authType = "VNC password"
        case .appleRemoteDesktop: stats.authType = "Apple Remote Desktop"
        case .ultraVNCMSLogonII: stats.authType = "UltraVNC MS-Logon II"
        @unknown default: stats.authType = "other (\(type.rawValue))"
        }
    }

    fileprivate func framebufferSizeChanged(_ size: CGSize, framebuffer: VNCFramebuffer) {
        framebufferSize = size
        pointer = CGPoint(x: size.width / 2, y: size.height / 2)
        self.framebuffer = framebuffer
        // A new size can mean a display was added or removed; look again once the
        // new picture has arrived.
        scanDisplays(after: .milliseconds(1500))
    }

    /// Works out where each display is. The server's own list when it sends one,
    /// otherwise from the black filler around the displays (`DisplayLayout`).
    func scanDisplays(after delay: Duration = .zero) {
        displayScan?.cancel()
        displayScan = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let framebuffer = self?.framebuffer,
                  let arrangements = self?.arrangements else { return }
            let found = await Task.detached(priority: .utility) {
                DisplayLayout.displays(in: framebuffer, arrangements: arrangements)
            }.value
            guard !Task.isCancelled, let self else { return }
            let changed = found != self.displays
            self.displays = found
            if changed, let index = self.selectedDisplay, !found.indices.contains(index) {
                self.selectedDisplay = nil
            }
            #if DEBUG
            print("[racklight] displays: \(found.map { "\(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))×\(Int($0.frame.height)) real \($0.label)" })")
            #endif
        }
    }

    /// A rectangle of the screen changed. Within a moment of a key press, a small
    /// change close to where you're typing is the text and caret. Anything else
    /// (the menu bar clock, another window updating, a big redraw) is ignored, so
    /// the zoom doesn't jump around.
    fileprivate func regionUpdated(_ rect: CGRect) {
        guard CACurrentMediaTime() - lastKeyAt < 0.35 else { return }
        guard rect.width >= 2, rect.height >= 6, rect.width <= 900, rect.height <= 160 else { return }
        // On the selected display, if there is one.
        if let focus = focusRect, !focus.intersects(rect) { return }
        // Not in any display's menu bar.
        let tops = displays.isEmpty ? [CGRect(origin: .zero, size: framebufferSize)] : displays.map(\.frame)
        if tops.contains(where: { $0.intersects(rect) && rect.minY - $0.minY < 56 }) { return }

        // Near the text you're typing, or near where you last clicked if this is the
        // first keystroke there. A new line can move down a little.
        let anchor = typingFocus.map { CGPoint(x: $0.maxX, y: $0.midY) } ?? lastClick
        guard let anchor else { return }
        let dx = rect.midX - anchor.x, dy = rect.midY - anchor.y
        guard abs(dx) < 700, dy > -120, dy < 200 else { return }

        if let current = typingFocus, abs(rect.midY - current.midY) < max(current.height, 24) {
            // Same line: follow the caret, keeping a little of the text before it.
            typingFocus = CGRect(x: max(rect.minX - 260, current.minX - 40), y: min(rect.minY, current.minY),
                                 width: min(rect.maxX - max(rect.minX - 260, current.minX - 40), 900),
                                 height: max(rect.height, current.height))
        } else {
            typingFocus = rect
        }
    }

    /// Where the last click landed, in framebuffer pixels: where typing will happen.
    @ObservationIgnored private var lastClick: CGPoint?

    fileprivate func cursorChanged(_ cursor: VNCCursor) {
        stats.serverCursor = !cursor.isEmpty
        cursorImage = cursor.isEmpty ? nil : cursor.cgImage
        cursorHotspot = cursor.cgHotspot
    }

    private func framePresented(renderMs: Double) {
        let now = CACurrentMediaTime()
        if !sawFirstFrame {
            sawFirstFrame = true
            stats.firstFrameMs = (now - connectStartedAt) * 1000
            // The whole picture has usually arrived a moment after the first frame.
            scanDisplays(after: .seconds(1))
        }
        if let sentAt = pendingInputAt {
            stats.recordInputLatency((now - sentAt) * 1000)
            pendingInputAt = nil
        }
        stats.recordFrame(renderMs: renderMs)
    }

    // MARK: Input (points are framebuffer pixels)

    func mouseMove(to point: CGPoint) {
        guard let connection else { return }
        let (x, y) = clamp(point)
        pointer = CGPoint(x: Int(x), y: Int(y))
        markInput()
        connection.mouseMove(x: x, y: y)
    }

    func mouseDown(_ button: VNCMouseButton, at point: CGPoint) {
        guard let connection else { return }
        let (x, y) = clamp(point)
        pointer = CGPoint(x: Int(x), y: Int(y))
        pressedButtons.insert(button.rawValue)
        markInput()
        // A click is where the next typing goes; forget the old line.
        lastClick = CGPoint(x: Int(x), y: Int(y))
        typingFocus = nil
        connection.mouseButtonDown(button, x: x, y: y)
    }

    func mouseUp(_ button: VNCMouseButton, at point: CGPoint) {
        guard let connection else { return }
        let (x, y) = clamp(point)
        pointer = CGPoint(x: Int(x), y: Int(y))
        pressedButtons.remove(button.rawValue)
        markInput()
        connection.mouseButtonUp(button, x: x, y: y)
        releaseOnceModifiers()
    }

    func click(_ button: VNCMouseButton, at point: CGPoint) {
        mouseDown(button, at: point)
        mouseUp(button, at: point)
    }

    func scroll(_ wheel: VNCMouseWheel, steps: UInt32, at point: CGPoint) {
        guard let connection, steps > 0 else { return }
        let (x, y) = clamp(point)
        markInput()
        connection.mouseWheel(wheel, x: x, y: y, steps: steps)
    }

    /// Presses keys in order, then releases them in reverse order.
    func press(_ keys: [VNCKeyCode]) {
        guard let connection, !keys.isEmpty else { return }
        markInput()
        lastKeyAt = CACurrentMediaTime()
        bridge?.watchForTyping()
        // A modifier held from the modifier keys is already down; pressing and
        // releasing it here would let go of it on the Mac.
        let held = heldModifiers.keys.map(\.key)
        let keys = keys.filter { !held.contains($0) }
        keys.forEach { connection.keyDown($0) }
        keys.reversed().forEach { connection.keyUp($0) }
        releaseOnceModifiers()
    }

    func keyDown(_ key: VNCKeyCode) {
        markInput()
        lastKeyAt = CACurrentMediaTime()
        bridge?.watchForTyping()
        connection?.keyDown(key)
    }

    func keyUp(_ key: VNCKeyCode) {
        connection?.keyUp(key)
        if !MacModifier.allCases.contains(where: { $0.key == key }) { releaseOnceModifiers() }
    }

    #if DEBUG
    /// Simulator UI checks without a server: the session pages over a blank screen.
    func pretendConnected(name: String) {
        machineName = name
        framebufferSize = CGSize(width: 1920, height: 1080)
        phase = .connected
    }
    #endif

    // MARK: Modifier keys

    /// How a modifier from the modifier keys is held: `.once` lets go after the
    /// next key or click (⌘, then C, copies); `.locked` stays down until tapped
    /// again (⌘ held while clicking several files, or ⌘ held while tapping Tab).
    enum ModifierHold { case once, locked }

    /// ⌃ ⌥ ⇧ ⌘ currently held down on the Mac from the modifier keys.
    private(set) var heldModifiers: [MacModifier: ModifierHold] = [:]

    /// Holds a modifier down on the Mac (`once` or `locked`), or lets go of it (nil).
    func setModifier(_ modifier: MacModifier, _ hold: ModifierHold?) {
        let wasDown = heldModifiers[modifier] != nil
        heldModifiers[modifier] = hold
        guard let connection else { return }
        if hold != nil && !wasDown {
            markInput()
            connection.keyDown(modifier.key)
        } else if hold == nil && wasDown {
            connection.keyUp(modifier.key)
        }
    }

    /// Lets go of every held modifier, so none stays down on the Mac.
    func releaseModifiers() {
        for modifier in Array(heldModifiers.keys) { setModifier(modifier, nil) }
    }

    /// After a key or a click: lets go of the modifiers held for just that one.
    private func releaseOnceModifiers() {
        for (modifier, hold) in heldModifiers where hold == .once { setModifier(modifier, nil) }
    }

    func type(_ text: String) {
        for character in text {
            if character == "\n" || character == "\r" {
                press([.return])
            } else {
                press(VNCKeyCode.keyCodesFrom(characters: String(character)))
            }
        }
    }

    private func markInput() {
        pendingInputAt = CACurrentMediaTime()
    }

    /// Where the pointer may go: the selected display, or the whole framebuffer.
    var pointerBounds: CGRect {
        focusRect ?? CGRect(origin: .zero, size: framebufferSize)
    }

    /// Keeps the pointer on the framebuffer, or on the selected display.
    private func clamp(_ point: CGPoint) -> (UInt16, UInt16) {
        let bounds = focusRect ?? CGRect(origin: .zero, size: framebufferSize)
        let x = min(max(point.x.rounded(), bounds.minX), max(bounds.maxX - 1, bounds.minX))
        let y = min(max(point.y.rounded(), bounds.minY), max(bounds.maxY - 1, bounds.minY))
        return (UInt16(max(x, 0)), UInt16(max(y, 0)))
    }
}

// MARK: - Delegate bridge

/// RoyalVNCKit calls its delegate on its own queues. This object answers credential
/// requests directly (so `completion` is always called) and forwards everything else
/// to the main actor.
private final class DelegateBridge: NSObject, VNCConnectionDelegate {
    weak var session: VNCSession?
    private let username: String
    private let password: String
    private let renderer: FrameRenderer

    init(session: VNCSession, username: String, password: String, renderer: FrameRenderer) {
        self.session = session
        self.username = username
        self.password = password
        self.renderer = renderer
    }

    func connection(_ connection: VNCConnection,
                    stateDidChange connectionState: VNCConnection.ConnectionState) {
        onMain { $0.stateChanged(connectionState) }
    }

    func connection(_ connection: VNCConnection,
                    credentialFor authenticationType: VNCAuthenticationType,
                    completion: @escaping (VNCCredential?) -> Void) {
        onMain { $0.authRequested(authenticationType) }

        if authenticationType.requiresUsername {
            completion(VNCUsernamePasswordCredential(username: username, password: password))
        } else if authenticationType.requiresPassword {
            completion(VNCPasswordCredential(password: password))
        } else {
            completion(nil)
        }
    }

    func connection(_ connection: VNCConnection,
                    didCreateFramebuffer framebuffer: VNCFramebuffer) {
        let size = framebuffer.cgSize
        onMain { $0.framebufferSizeChanged(size, framebuffer: framebuffer) }
    }

    func connection(_ connection: VNCConnection,
                    didResizeFramebuffer framebuffer: VNCFramebuffer) {
        let size = framebuffer.cgSize
        onMain { $0.framebufferSizeChanged(size, framebuffer: framebuffer) }
    }

    func connection(_ connection: VNCConnection,
                    didUpdateFramebuffer framebuffer: VNCFramebuffer,
                    x: UInt16, y: UInt16,
                    width: UInt16, height: UInt16) {
        renderer.framebufferUpdated(framebuffer)
        // Only right after a key press: otherwise every changed rectangle (video,
        // a clock) would hop to the main thread for nothing.
        guard typingWindow.withLock({ CACurrentMediaTime() < $0 }) else { return }
        let rect = CGRect(x: Int(x), y: Int(y), width: Int(width), height: Int(height))
        onMain { $0.regionUpdated(rect) }
    }

    /// Until when update rectangles are reported as typing.
    private let typingWindow = OSAllocatedUnfairLock(initialState: CFTimeInterval(0))

    func watchForTyping() {
        typingWindow.withLock { $0 = CACurrentMediaTime() + 0.35 }
    }

    func connection(_ connection: VNCConnection,
                    didUpdateCursor cursor: VNCCursor) {
        onMain { $0.cursorChanged(cursor) }
    }

    private func onMain(_ body: @escaping @MainActor (VNCSession) -> Void) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let session = self?.session else { return }
                body(session)
            }
        }
    }
}
