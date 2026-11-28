import SwiftUI

/// Full-screen remote desktop with a small control bar and the spike stats overlay.
struct RemoteView: View {
    let session: VNCSession

    @Environment(\.skin) private var skin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mode: InputMode
    @State private var keyboardVisible = false
    @State private var showStats = false
    /// The screen fills the whole phone: no bar, no pad.
    @State private var fullScreen = false

    init(session: VNCSession) {
        self.session = session
        // One-time seed: where the session asked to start (Screen or Trackpad).
        _mode = State(initialValue: session.initialInputMode)
    }

    /// In full screen the pad is gone, so pad mode becomes trackpad-on-the-screen.
    private var screenMode: InputMode {
        fullScreen && mode == .pad ? .trackpad : mode
    }

    private var showsPad: Bool { mode == .pad && !fullScreen }

    var body: some View {
        ZStack(alignment: .top) {
            // One screen view in every mode, so switching never recreates it (a new
            // one would stay blank until the Mac sends the next update).
            GeometryReader { proxy in
                VStack(spacing: 12) {
                    RemoteScreenRepresentable(session: session,
                                              framebufferSize: session.framebufferSize,
                                              cursor: session.cursorImage,
                                              hotspot: session.cursorHotspot,
                                              pointer: session.pointer,
                                              mode: screenMode,
                                              keyboardVisible: keyboardVisible,
                                              focusRect: session.focusRect,
                                              focusStretch: session.focusStretch)
                        .frame(height: showsPad ? proxy.size.height * 0.36 : proxy.size.height)
                        .clipShape(RoundedRectangle(cornerRadius: showsPad ? max(skin.palette.radius, 4) : 0,
                                                    style: .continuous))
                        .overlay {
                            // In pad mode the screen is a framed window, visible even before
                            // the first frame arrives.
                            if showsPad {
                                RoundedRectangle(cornerRadius: max(skin.palette.radius, 4), style: .continuous)
                                    .strokeBorder(skin.palette.stroke, lineWidth: skin.palette.strokeWidth)
                                    .allowsHitTesting(false)
                            }
                        }
                    if showsPad {
                        TrackpadSurface(session: session)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.top, showsPad ? 60 : 0)
                .padding(.horizontal, showsPad ? 12 : 0)
                .padding(.bottom, showsPad ? 8 : 0)
            }
            .ignoresSafeArea(edges: showsPad ? [] : .all)
            .animation(reduceMotion ? Feel.reduced : Feel.panel, value: showsPad)

            if fullScreen {
                FullScreenControls(session: session) { fullScreen = false }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .transition(.opacity)
            } else {
                controlBar
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if session.phase == .connecting {
                skin.connectingCard(name: session.machineName) { session.disconnect() }
                    .frame(maxHeight: .infinity)
                    // Stays above the pad while the pad animates in.
                    .zIndex(2)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .background(skin.background)
        .animation(reduceMotion ? Feel.reduced : Feel.panel, value: fullScreen)
        .overlay(alignment: .bottomLeading) {
            if showStats && !fullScreen {
                StatsOverlay(stats: session.stats,
                             framebufferSize: session.framebufferSize,
                             renderPath: session.renderPath)
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    private var controlBar: some View {
        HStack(spacing: 6) {
            Button {
                session.disconnect()
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(SkinKeyStyle(skin: skin, destructive: true))
            .accessibilityLabel("Disconnect")

            Button {
                mode = mode.next
            } label: {
                Label(mode.label, systemImage: mode.symbol)
                    .labelStyle(.iconOnly)
            }
            .accessibilityLabel("Input: \(mode.label)")
            .accessibilityHint("Switches between touch, trackpad and pad")

            if session.displays.count > 1 {
                DisplayMenu(session: session)
            }

            Spacer(minLength: 0)

            Button("esc") { session.press([.escape]) }

            Button {
                keyboardVisible.toggle()
            } label: {
                Image(systemName: keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
            }
            .accessibilityLabel(keyboardVisible ? "Hide keyboard" : "Show keyboard")

            Button {
                fullScreen = true
                keyboardVisible = false
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .accessibilityLabel("Full screen")

            Menu {
                Button("Send Tab", systemImage: "arrow.right.to.line") { session.press([.tab]) }
                Toggle("Show stats", isOn: $showStats)
                Picker("Render path", selection: Binding(get: { session.renderPath },
                                                         set: { session.renderPath = $0 })) {
                    ForEach(FrameRenderer.Path.allCases) { Text($0.label).tag($0) }
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .accessibilityLabel("Session options")
        }
        .buttonStyle(SkinKeyStyle(skin: skin))
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .background {
            skin.controlBarBackground
        }
    }
}

/// Pick one display to show on its own, or all of them.
private struct DisplayMenu: View {
    let session: VNCSession

    var body: some View {
        Menu {
            Picker("Display", selection: Binding(get: { session.selectedDisplay ?? -1 },
                                                 set: { session.selectedDisplay = $0 < 0 ? nil : $0 })) {
                Label("All displays", systemImage: "rectangle.3.group").tag(-1)
                ForEach(Array(session.displays.enumerated()), id: \.offset) { index, display in
                    Label("Display \(index + 1) · \(display.label)", systemImage: "display").tag(index)
                }
            }
            Button("Find displays again", systemImage: "arrow.clockwise") { session.scanDisplays() }
        } label: {
            Image(systemName: session.selectedDisplay == nil ? "rectangle.3.group" : "display")
        }
        .accessibilityLabel("Displays")
        .accessibilityValue(session.selectedDisplay.map { "Display \($0 + 1)" } ?? "All displays")
    }
}

/// What's left on screen in full screen: the display picker and a way back, small
/// and faded so they stay out of the way of the Mac's menu bar.
private struct FullScreenControls: View {
    let session: VNCSession
    let onExit: () -> Void

    @Environment(\.skin) private var skin
    @State private var faded = false

    var body: some View {
        HStack(spacing: 6) {
            if session.displays.count > 1 {
                DisplayMenu(session: session)
            }
            Button(action: onExit) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
            }
            .accessibilityLabel("Exit full screen")
        }
        .buttonStyle(SkinKeyStyle(skin: skin))
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .opacity(faded ? 0.35 : 1)
        .task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(.easeOut(duration: 0.4)) { faded = true }
        }
        .onTapGesture {} // keeps taps on the capsule from reaching the screen
    }
}

struct RemoteScreenRepresentable: UIViewRepresentable {
    let session: VNCSession
    let framebufferSize: CGSize
    let cursor: CGImage?
    let hotspot: CGPoint
    let pointer: CGPoint
    let mode: InputMode
    let keyboardVisible: Bool
    let focusRect: CGRect?
    let focusStretch: CGFloat

    func makeUIView(context: Context) -> RemoteScreenContainer {
        RemoteScreenContainer(session: session)
    }

    func updateUIView(_ view: RemoteScreenContainer, context: Context) {
        view.mode = mode
        view.focusStretch = focusStretch
        view.focusRect = focusRect
        // Letterbox colour follows the skin, read from the environment that hosts this view.
        let backdrop = context.environment.skin.backgroundUIColor
        view.backgroundColor = backdrop
        view.framebufferView.layer.backgroundColor = backdrop.cgColor
        view.update(framebufferSize: framebufferSize, cursor: cursor, hotspot: hotspot, pointer: pointer)
        view.setKeyboardVisible(keyboardVisible)
    }
}

struct StatsOverlay: View {
    let stats: SessionStats
    let framebufferSize: CGSize
    let renderPath: FrameRenderer.Path

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row("fb", "\(Int(framebufferSize.width))×\(Int(framebufferSize.height))")
            row("auth", stats.authType)
            row("auth asked", ms(stats.authAskedMs))
            row("connect", ms(stats.connectMs))
            row("1st frame", ms(stats.firstFrameMs))
            row("fps / upd", "\(stats.framesPerSecond) / \(stats.updatesPerSecond)")
            row("build", String(format: "%.1f avg  %.1f max ms", stats.buildMsAvg, stats.buildMsMax))
            row("worst main", String(format: "%.0f ms", stats.worstMainFrameMs))
            row("input→frame", "\(ms(stats.inputLatencyMs))  avg \(ms(stats.inputLatencyAvgMs))")
            row("memory", String(format: "%.0f MB", stats.memoryMB))
            row("cursor", stats.serverCursor ? "shape sent, drawn locally" : "painted by server")
            row("path", renderPath.label)
        }
        .font(.system(size: 10, design: .monospaced))
        .foregroundStyle(.white)
        .padding(8)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.white.opacity(0.55)).frame(width: 74, alignment: .leading)
            Text(value)
        }
    }

    private func ms(_ value: Double?) -> String {
        value.map { String(format: "%.0f ms", $0) } ?? "–"
    }
}
