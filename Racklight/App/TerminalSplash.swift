import SwiftUI

/// The launch splash, played on the crab itself: its shell is a computer, and its screen
/// is the terminal. The crab scuttles in and lands while the name settles under it; its
/// screen switches on to a green prompt and it types `shellet` with its raised claw, a
/// tap per letter. On return the screen shows the app, and we zoom into it until the app
/// fills the display (it has been loading underneath the whole time).
///
/// About 1.6 s; a tap skips it. It starts on the same dark as the launch screen and the
/// app icon (`LaunchBackground`). Reduce Motion: the crab with the command on its screen,
/// a short hold, a fade.
struct TerminalSplash: View {
    let finish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var walks = 0
    @State private var landed = false
    @State private var on = false
    @State private var typed = ""
    @State private var taps = 0
    @State private var through = false
    @State private var zoom: CGFloat = 1
    /// How far to zoom for the screen to cover the display.
    @State private var reach: CGFloat = 20
    @State private var faded = false
    @State private var finished = false
    /// The middle of the crab's screen, in the splash's own space: the zoom centres here.
    @State private var screen: CGPoint?

    private static let background = Color("LaunchBackground")
    /// The shell's cream, for the name.
    private static let ink = Color(hex: 0xF4EADB)
    static let phosphor = Color(hex: 0x7CE36B)
    private static let crabSize: CGFloat = 176
    private static let command = "shellet"
    /// Where the screen sits in the wave pose and how big it is, as fractions of the
    /// crab's frame (measured from the image's dark screen pixels), and its tilt.
    static let screenSpot = UnitPoint(x: 0.466, y: 0.233)
    static let screenSize = CGSize(width: 0.44, height: 0.30)
    static let screenTilt: Double = -4
    private static let settle = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.3)
    /// Into the screen: eases in, then rushes, like leaning in close.
    private static let dive = Animation.timingCurve(0.55, 0, 0.8, 0.4, duration: 0.42)

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Self.background
                lockup(travel: proxy.size.width * 0.8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scaleEffect(zoom, anchor: anchor(in: proxy.size))
            }
            .coordinateSpace(.named(Space.splash))
            .mask { window(in: proxy.size) }
            .onAppear { reach = reachToFill(proxy.size) }
        }
        .ignoresSafeArea()
        .opacity(faded ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { skip() }
        .accessibilityHidden(true)
        .task { await play() }
    }

    private var still: Bool { reduceMotion }

    // MARK: Pieces

    private func lockup(travel: CGFloat) -> some View {
        VStack(spacing: 6) {
            crab(travel: travel)
            Text("Shellet")
                .font(.system(size: 44, weight: .heavy, design: .rounded))
                .tracking(-0.8)
                .foregroundStyle(Self.ink)
                .opacity(landed || still ? 1 : 0)
                .offset(y: landed || still ? 0 : 12)
        }
    }

    private func crab(travel: CGFloat) -> some View {
        // A still, invisible slot holds the crab's resting place and is what gets
        // measured; the walking crab draws over it, so its offsets never leak in.
        MascotArt(name: "MascotWave")
            .frame(width: Self.crabSize, height: Self.crabSize)
            .hidden()
            .background {
                GeometryReader { geo in
                    Color.clear.onAppear {
                        let frame = geo.frame(in: .named(Space.splash))
                        screen = CGPoint(x: frame.minX + frame.width * Self.screenSpot.x,
                                         y: frame.minY + frame.height * Self.screenSpot.y)
                    }
                }
            }
            .overlay {
                TerminalCrab(taps: taps, on: on, typed: typed, cursor: on && !through)
                    .frame(width: Self.crabSize, height: Self.crabSize)
                    .keyframeAnimator(initialValue: Step(away: still ? 0 : 1), trigger: walks) { crab, step in
                        crab
                            .scaleEffect(x: 1 / step.squash, y: step.squash, anchor: .bottom)
                            .rotationEffect(.degrees(step.tilt), anchor: .bottom)
                            .offset(x: step.away * travel, y: step.bob)
                    } keyframes: { _ in
                        // Sideways, the way crabs walk, slowing as it arrives.
                        KeyframeTrack(\.away) {
                            CubicKeyframe(0.45, duration: 0.2)
                            CubicKeyframe(0, duration: 0.22)
                        }
                        KeyframeTrack(\.tilt) {
                            LinearKeyframe(-6, duration: 0.08)
                            LinearKeyframe(6, duration: 0.09)
                            LinearKeyframe(-5, duration: 0.09)
                            LinearKeyframe(3, duration: 0.08)
                            LinearKeyframe(0, duration: 0.07)
                        }
                        KeyframeTrack(\.bob) {
                            LinearKeyframe(-8, duration: 0.08)
                            LinearKeyframe(0, duration: 0.09)
                            LinearKeyframe(-6, duration: 0.09)
                            LinearKeyframe(0, duration: 0.08)
                        }
                        // And a hop as it lands.
                        KeyframeTrack(\.squash) {
                            LinearKeyframe(1, duration: 0.4)
                            CubicKeyframe(0.9, duration: 0.06)
                            SpringKeyframe(1, duration: 0.3, spring: .bouncy(extraBounce: 0.15))
                        }
                    }
                    // Each key press nudges it down a hair, as if leaning on the keys.
                    .keyframeAnimator(initialValue: 0.0, trigger: taps) { crab, dip in
                        crab.offset(y: dip)
                    } keyframes: { _ in
                        CubicKeyframe(2, duration: 0.03)
                        CubicKeyframe(0, duration: 0.06)
                    }
            }
    }

    private func anchor(in size: CGSize) -> UnitPoint {
        guard let screen, size.width > 0, size.height > 0 else { return .center }
        return UnitPoint(x: screen.x / size.width, y: screen.y / size.height)
    }

    private func reachToFill(_ size: CGSize) -> CGFloat {
        let w = Self.crabSize * Self.screenSize.width, h = Self.crabSize * Self.screenSize.height
        // Overshoot, so the screen has covered the display before the dive ends (and
        // a tilted screen needs a little more to reach the corners).
        return max(size.width / w, size.height / h) * 1.8
    }

    /// The splash, with the crab's screen cut out once it shows the app. The cut-out
    /// grows with the zoom, so the app inside the screen is what fills the display.
    private func window(in size: CGSize) -> some View {
        let centre = screen ?? CGPoint(x: size.width / 2, y: size.height / 2)
        let w = Self.crabSize * Self.screenSize.width, h = Self.crabSize * Self.screenSize.height
        return ZStack {
            Rectangle()
            RoundedRectangle(cornerRadius: w * 0.09, style: .continuous)
                .frame(width: w, height: h)
                .scaleEffect(zoom)
                .rotationEffect(.degrees(Self.screenTilt))
                .position(centre)
                .opacity(through ? 1 : 0)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
    }

    // MARK: Timeline

    private func play() async {
        do {
            if still {
                on = true
                typed = Self.command
                try await Task.sleep(for: .milliseconds(700))
                withAnimation(Feel.reduced) { faded = true }
                try await Task.sleep(for: .milliseconds(150))
                done()
                return
            }
            // A beat for iOS's own launch zoom.
            try await Task.sleep(for: .milliseconds(60))
            walks += 1
            try await Task.sleep(for: .milliseconds(300))

            // Landed: the name settles in under it, and its screen switches on.
            withAnimation(Self.settle) { landed = true }
            try await Task.sleep(for: .milliseconds(140))
            withAnimation(.easeOut(duration: 0.12)) { on = true }
            try await Task.sleep(for: .milliseconds(160))

            // It types the command on its own screen, a claw tap per letter...
            for letter in Self.command {
                typed.append(letter)
                taps += 1
                try await Task.sleep(for: .milliseconds(48))
            }
            // ...and return: the screen shows the app, and in we go.
            try await Task.sleep(for: .milliseconds(90))
            taps += 1
            withAnimation(.easeOut(duration: 0.12)) { through = true }
            withAnimation(Self.dive) { zoom = reach }
            // The last of the bezel melts away as it rushes past, rather than popping.
            withAnimation(.easeIn(duration: 0.12).delay(0.3)) { faded = true }
            try await Task.sleep(for: .milliseconds(440))
            done()
        } catch {
            // Cancelled: the view went away (or was skipped).
        }
    }

    private func skip() {
        guard !finished else { return }
        withAnimation(Feel.exit) { faded = true }
        Task {
            try? await Task.sleep(for: .milliseconds(130))
            done()
        }
    }

    private func done() {
        guard !finished else { return }
        finished = true
        finish()
    }

    // MARK: Types

    private enum Space { static let splash = "terminalSplash" }

    /// One frame of the walk in: how far off to the side (as a fraction of the travel),
    /// the step's lean and bounce, and the landing squash.
    private struct Step {
        var away: CGFloat
        var tilt: Double = 0
        var bob: CGFloat = 0
        var squash: CGFloat = 1
    }
}

/// The wave pose in two layers, its screen a little terminal: a green prompt and what's
/// been typed. The raised claw taps down once for each key (`taps`).
private struct TerminalCrab: View {
    var taps: Int
    var on: Bool
    var typed: String
    var cursor: Bool

    var body: some View {
        ZStack {
            MascotArt(name: "MascotWaveBody")
            GeometryReader { geo in
                let w = geo.size.width * TerminalSplash.screenSize.width
                let h = geo.size.height * TerminalSplash.screenSize.height
                ZStack(alignment: .leading) {
                    // The tube warming up: a faint green glow.
                    RadialGradient(colors: [TerminalSplash.phosphor.opacity(0.22), .clear],
                                   center: .center, startRadius: 0, endRadius: w * 0.7)
                    HStack(spacing: 0) {
                        Text("$ ").foregroundStyle(TerminalSplash.phosphor)
                        Text(typed).foregroundStyle(TerminalSplash.phosphor.opacity(0.92))
                        if cursor {
                            Rectangle()
                                .fill(TerminalSplash.phosphor)
                                .frame(width: geo.size.width * 0.03, height: geo.size.width * 0.06)
                        }
                    }
                    .font(.system(size: geo.size.width * 0.062, weight: .bold, design: .monospaced))
                    .shadow(color: TerminalSplash.phosphor.opacity(0.7), radius: 2)
                    .padding(.leading, w * 0.1)
                    // Below the glass highlight in the top-left corner.
                    .offset(y: h * 0.12)
                }
                .frame(width: w, height: h)
                .clipShape(RoundedRectangle(cornerRadius: w * 0.09, style: .continuous))
                .rotationEffect(.degrees(TerminalSplash.screenTilt))
                .position(x: geo.size.width * TerminalSplash.screenSpot.x,
                          y: geo.size.height * TerminalSplash.screenSpot.y)
                .opacity(on ? 1 : 0)
            }
            MascotArt(name: "MascotWaveClaw")
                .keyframeAnimator(initialValue: 0.0, trigger: taps) { claw, angle in
                    claw.rotationEffect(.degrees(angle), anchor: WavingCrab.pivot)
                } keyframes: { _ in
                    CubicKeyframe(20, duration: 0.03)
                    CubicKeyframe(0, duration: 0.07)
                }
        }
    }
}

#Preview {
    ZStack {
        Color(hex: 0xF4F1EA).ignoresSafeArea()
        Text("The app underneath")
        TerminalSplash {}
    }
}
