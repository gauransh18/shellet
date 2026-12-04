import SwiftUI

/// Hither's mascot: a little hermit crab that carries its computer around as a shell,
/// the way Hither carries your Mac around in your pocket. The art lives in the asset
/// catalog as one image per pose (`scripts/mascot-assets.py` makes them from
/// `art/mascot/`); it's the same in every skin, so the crab is the one thing that
/// stays put when the look changes.
enum MascotPose: String, CaseIterable {
    /// Standing, happy, looking at you. The splash and the connecting card.
    case hello
    /// One claw up: welcome, nothing set up yet.
    case wave
    /// Tucked into its shell, screen off: a computer that's asleep or out of reach.
    case sleep
    /// Scratching its head: something went wrong.
    case worried

    var assetName: String { "Mascot" + rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

struct Mascot: View {
    let pose: MascotPose
    var size: CGFloat = 120
    /// Hops in once when it first appears, as if it just scuttled over.
    var arrives = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var here = false

    var body: some View {
        art
            .frame(width: size, height: size)
            .scaleEffect(here || !arrives || reduceMotion ? 1 : 0.7, anchor: .bottom)
            .offset(y: here || !arrives || reduceMotion ? 0 : size * 0.08)
            .opacity(here || !arrives || reduceMotion ? 1 : 0)
            .onAppear {
                guard arrives, !reduceMotion else { return }
                withAnimation(.bouncy(duration: 0.45, extraBounce: 0.12)) { here = true }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var art: some View {
        if pose == .wave && !reduceMotion {
            // Waves hello when it shows up, now and then while it waits, and when tapped.
            WavingCrab(waves: waveTrigger)
                .contentShape(Rectangle())
                .onTapGesture { taps += 1 }
                .task {
                    // After the hop in, then every so often while it's on screen.
                    try? await Task.sleep(for: .milliseconds(arrives ? 380 : 150))
                    while !Task.isCancelled {
                        ticks += 1
                        try? await Task.sleep(for: .seconds(7))
                    }
                }
        } else {
            MascotArt(name: pose.assetName)
        }
    }

    @State private var ticks = 0
    @State private var taps = 0
    private var waveTrigger: Int { ticks + taps }
}

struct MascotArt: View {
    let name: String

    var body: some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
    }
}

/// The wave pose in two layers: the crab, and its raised claw turning where it meets
/// the arm. Each change of `waves` is one wave (a few back-and-forths, ~0.7 s).
struct WavingCrab: View {
    var waves: Int

    /// Where the claw meets the arm, in the image's frame (printed by
    /// scripts/mascot-assets.py).
    static let pivot = UnitPoint(x: 0.808, y: 0.699)

    var body: some View {
        ZStack {
            MascotArt(name: "MascotWaveBody")
            MascotArt(name: "MascotWaveClaw")
                .keyframeAnimator(initialValue: 0.0, trigger: waves) { claw, angle in
                    claw.rotationEffect(.degrees(angle), anchor: Self.pivot)
                } keyframes: { _ in
                    // Toward its head and back out, twice, settling where it started.
                    CubicKeyframe(-22, duration: 0.15)
                    CubicKeyframe(12, duration: 0.16)
                    CubicKeyframe(-18, duration: 0.15)
                    SpringKeyframe(0, duration: 0.24, spring: .bouncy(extraBounce: 0.1))
                }
        }
    }
}

/// The crab sidestepping back and forth, the way crabs do, while something is under
/// way (connecting). Only runs while it's on screen, and stands still under Reduce Motion.
struct MascotScuttle: View {
    var size: CGFloat = 84

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Mascot(pose: .hello, size: size, arrives: false)
        } else {
            Mascot(pose: .hello, size: size, arrives: false)
                .phaseAnimator([-1.0, 1.0]) { crab, side in
                    crab
                        .offset(x: side * size * 0.07)
                        .rotationEffect(.degrees(side * 3), anchor: .bottom)
                } animation: { _ in .easeInOut(duration: 0.32) }
        }
    }
}

#Preview {
    HStack {
        ForEach(MascotPose.allCases, id: \.self) { Mascot(pose: $0, size: 90) }
    }
    .padding()
}
