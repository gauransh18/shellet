import SwiftUI

/// Full-screen remote desktop with a small control bar and the spike stats overlay.
struct RemoteView: View {
    let session: VNCSession

    @State private var mode: InputMode = .touch
    @State private var keyboardVisible = false
    @State private var showStats = false

    var body: some View {
        ZStack(alignment: .top) {
            RemoteScreenRepresentable(session: session,
                                      framebufferSize: session.framebufferSize,
                                      cursor: session.cursorImage,
                                      hotspot: session.cursorHotspot,
                                      pointer: session.pointer,
                                      mode: mode,
                                      keyboardVisible: keyboardVisible)
                .ignoresSafeArea()

            controlBar
                .padding(.horizontal, 12)
                .padding(.top, 4)

            if session.phase == .connecting {
                ConnectingCard(name: session.machineName) { session.disconnect() }
                    .frame(maxHeight: .infinity)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .background(Theme.background)
        .overlay(alignment: .bottomLeading) {
            if showStats {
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
        HStack(spacing: 8) {
            Button {
                session.disconnect()
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(KeycapStyle(tint: Theme.alert))
            .accessibilityLabel("Disconnect")

            Button {
                mode = mode == .touch ? .trackpad : .touch
            } label: {
                Label(mode.label, systemImage: mode == .touch ? "hand.point.up.left" : "rectangle.and.hand.point.up.left")
                    .labelStyle(.iconOnly)
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel("Input: \(mode.label)")
            .accessibilityHint("Switches between touch and trackpad")

            Spacer(minLength: 0)

            Button("esc") { session.press([.escape]) }
            Button("tab") { session.press([.tab]) }

            Button {
                keyboardVisible.toggle()
            } label: {
                Image(systemName: keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
            }
            .accessibilityLabel(keyboardVisible ? "Hide keyboard" : "Show keyboard")

            Menu {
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
        .buttonStyle(KeycapStyle())
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background {
            Capsule()
                .fill(Theme.background.opacity(0.82))
                .overlay(Capsule().strokeBorder(Theme.edge, lineWidth: 1))
                .shadow(color: Theme.shade.opacity(0.6), radius: 12, y: 4)
        }
    }
}

/// Shown over the black screen until the first frame arrives. The radar is the only
/// looping animation in the remote view, and it's gone once connected.
private struct ConnectingCard: View {
    let name: String
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            RadarPulse(size: 54)
            VStack(spacing: 4) {
                // Lowercase mono, the same voice as the tiles' "offline" and "12 ms".
                Text("connecting…")
                    .font(.system(.caption, design: .monospaced).weight(.medium))
                    .foregroundStyle(Theme.led)
                Text(name)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Button("Cancel", action: onCancel)
                .buttonStyle(KeycapStyle(tint: Theme.secondaryText))
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .bay(cornerRadius: 26, tint: Theme.led, tintStrength: 0.2)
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

    func makeUIView(context: Context) -> RemoteScreenContainer {
        RemoteScreenContainer(session: session)
    }

    func updateUIView(_ view: RemoteScreenContainer, context: Context) {
        view.mode = mode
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
        .foregroundStyle(Theme.led)
        .padding(8)
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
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
