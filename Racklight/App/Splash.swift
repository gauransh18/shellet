import SwiftUI

/// The first second of Shellet, over the app while it loads underneath. Two styles: the
/// crab typing at a terminal (the default) and the crab waving (the original, kept as a
/// backup). `-splash.style wave` picks the backup; `-rlSkipSplash YES` turns it off
/// (screenshots).
struct SplashView: View {
    let finish: () -> Void

    enum Style: String { case terminal, wave }

    static var isDisabled: Bool { UserDefaults.standard.bool(forKey: "rlSkipSplash") }

    static var style: Style {
        UserDefaults.standard.string(forKey: "splash.style").flatMap(Style.init(rawValue:)) ?? .terminal
    }

    var body: some View {
        switch Self.style {
        case .terminal: TerminalSplash(finish: finish)
        case .wave: WaveSplash(finish: finish)
        }
    }
}

/// The first launch splash, kept as the backup style (`-splash.style wave`). The crab scuttles in sideways from the edge, lands with
/// a little hop and waves, while the name settles under it (its shell is the computer).
/// Then its computer screen lights up and opens outward to show the app, which has been
/// loading underneath the whole time.
///
/// About 1.3 s once iOS's launch zoom ends: ~0.4 s in, a wave, ~0.34 s out. It starts on
/// the same dark as the static launch screen and the app icon (`LaunchBackground`), so
/// icon, launch screen and splash read as one moment. A tap skips it. Reduce Motion: the
/// crab and name, a short hold, a fade.
struct WaveSplash: View {
    let finish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var walks = 0
    @State private var landed = false
    @State private var waves = 0
    @State private var lit = false
    @State private var opened = false
    @State private var faded = false
    @State private var finished = false
    /// The middle of the crab's computer screen, in the splash's own space: the app
    /// opens out from here.
    @State private var screen: CGPoint?

    private static let background = Color("LaunchBackground")
    /// The shell's cream, for the name.
    private static let ink = Color(hex: 0xF4EADB)
    /// A warm CRT glow for the screen turning on.
    private static let glow = Color(hex: 0xFFB347)
    private static let crabSize: CGFloat = 176
    /// Where the screen sits inside the crab image, and how big it is, as fractions of
    /// its frame (measured from the wave pose's dark screen pixels).
    private static let screenSpot = UnitPoint(x: 0.47, y: 0.23)
    private static let screenSize = CGSize(width: 0.46, height: 0.32)
    /// Quick out, long settle.
    private static let settle = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.3)
    /// The opening: eases in so it reads as the screen opening up, then rushes to the edges.
    private static let open = Animation.timingCurve(0.5, 0, 0.75, 0.6, duration: 0.34)

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Self.background
                lockup(travel: proxy.size.width * 0.8)
            }
            .coordinateSpace(.named(Space.splash))
            .mask { hole(in: proxy.size) }
        }
        .ignoresSafeArea()
        .opacity(faded ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { skip() }
        .accessibilityHidden(true)
        .task { await play() }
    }

    // MARK: Pieces

    private var still: Bool { reduceMotion }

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
                walker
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
                        // Little steps on the way in.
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
            }
    }

    /// The crab itself: waving (unless motion is reduced), with its screen able to light up.
    private var walker: some View {
        Group {
            if still {
                MascotArt(name: "MascotWave")
            } else {
                WavingCrab(waves: waves)
            }
        }
        .frame(width: Self.crabSize, height: Self.crabSize)
        .overlay {
            GeometryReader { geo in
                RadialGradient(colors: [Self.glow, Self.glow.opacity(0.55), Self.glow.opacity(0)],
                               center: .center, startRadius: 0,
                               endRadius: geo.size.width * Self.screenSize.width * 0.6)
                    .frame(width: geo.size.width * Self.screenSize.width,
                           height: geo.size.height * Self.screenSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: geo.size.width * 0.05, style: .continuous))
                    .rotationEffect(.degrees(-4))
                    .position(x: geo.size.width * Self.screenSpot.x, y: geo.size.height * Self.screenSpot.y)
                    .blendMode(.plusLighter)
                    .opacity(lit ? 0.9 : 0)
            }
        }
    }

    /// The splash with a growing hole punched at the crab's screen.
    private func hole(in size: CGSize) -> some View {
        let origin = screen ?? CGPoint(x: size.width / 2, y: size.height / 2)
        let reach = [CGPoint.zero, CGPoint(x: size.width, y: 0), CGPoint(x: 0, y: size.height), CGPoint(x: size.width, y: size.height)]
            .map { hypot($0.x - origin.x, $0.y - origin.y) }
            .max() ?? 0
        return ZStack {
            Rectangle()
            Circle()
                .frame(width: reach * 2, height: reach * 2)
                .scaleEffect(opened ? 1 : 0.001)
                .position(origin)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
    }

    // MARK: Timeline

    private func play() async {
        do {
            if still {
                try await Task.sleep(for: .milliseconds(500))
                withAnimation(Feel.reduced) { faded = true }
                try await Task.sleep(for: .milliseconds(150))
                done()
                return
            }
            // A beat for iOS's own launch zoom (loading the app already covers most of it).
            try await Task.sleep(for: .milliseconds(60))
            walks += 1
            try await Task.sleep(for: .milliseconds(300))

            // Landed: the name settles in under it, and it waves hello.
            withAnimation(Self.settle) { landed = true }
            try await Task.sleep(for: .milliseconds(120))
            waves += 1
            try await Task.sleep(for: .milliseconds(480))

            // The screen comes on...
            withAnimation(.easeOut(duration: 0.16)) { lit = true }
            try await Task.sleep(for: .milliseconds(160))

            // ...and opens: the app shows through from it outward.
            withAnimation(Self.open) { opened = true }
            try await Task.sleep(for: .milliseconds(340))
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

    private enum Space { static let splash = "splash" }

    /// One frame of the walk in: how far off to the side (as a fraction of the travel),
    /// the step's lean and bounce, and the landing squash.
    private struct Step {
        var away: CGFloat
        var tilt: Double = 0
        var bob: CGFloat = 0
        var squash: CGFloat = 1
    }
}

#Preview {
    ZStack {
        Color(hex: 0xF4F1EA).ignoresSafeArea()
        Text("The app underneath")
        SplashView {}
    }
}
