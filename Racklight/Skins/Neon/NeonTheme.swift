import SwiftUI

/// The "Night Rack" skin: palette, type and building blocks.
enum Neon {
    /// Racklight's look: a server rack at night. Dark bays, green status LEDs, and a
    /// colour per machine so each card is recognisable at a glance.
    enum Theme {
        static let backgroundUIColor = UIColor(red: 0.027, green: 0.035, blue: 0.058, alpha: 1)
        static let background = Color(uiColor: backgroundUIColor)
        /// Shadows carry the background's navy instead of flat black.
        static let shade = Color(red: 0.0, green: 0.012, blue: 0.05)
        static let panel = Color(red: 0.071, green: 0.082, blue: 0.118)
        static let panelRaised = Color(red: 0.102, green: 0.114, blue: 0.157)
        static let edge = Color.white.opacity(0.09)

        static let led = Color(red: 0.32, green: 0.96, blue: 0.62)
        static let ledDim = Color(white: 0.30)
        static let amber = Color(red: 1.0, green: 0.74, blue: 0.28)
        static let alert = Color(red: 1.0, green: 0.42, blue: 0.38)

        static let secondaryText = Color.white.opacity(0.62)
        static let tertiaryText = Color.white.opacity(0.38)

        /// Critically damped for UI that just appears; a little bounce for presses.
        // Motion comes from the app's one feel (Feel.swift); the skin only names its uses.
        static var settle: Animation { Feel.pop }

        /// A stable colour for a machine, from its name. `String.hashValue` changes every
        /// launch, so this uses FNV-1a.
        static func accent(for seed: String) -> Color {
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in seed.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x100_0000_01b3
            }
            // FNV's low bits barely change between similar names; mix them first.
            hash ^= hash >> 33
            hash = hash &* 0xff51_afd7_ed55_8ccd
            hash ^= hash >> 33
            return palette[Int(hash % UInt64(palette.count))]
        }

        /// Hues picked to read well on the dark panels and stay distinct from each other.
        private static let palette: [Color] = [
            // Muted so they tell machines apart without competing with the green LED,
            // which stays the only colour that means "do this" or "it's up".
            Color(red: 0.50, green: 0.84, blue: 0.78), // aqua
            Color(red: 0.55, green: 0.70, blue: 0.94), // sky
            Color(red: 0.70, green: 0.64, blue: 0.94), // violet
            Color(red: 0.92, green: 0.62, blue: 0.78), // rose
            Color(red: 0.94, green: 0.66, blue: 0.56), // coral
            Color(red: 0.92, green: 0.78, blue: 0.50), // sand
            Color(red: 0.72, green: 0.86, blue: 0.56), // sage
            Color(red: 0.86, green: 0.84, blue: 0.70)  // stone
        ]
    }

    // MARK: - Backdrop

    /// Near-black with a faint dot grid, like perforated rack panels, and a soft glow
    /// from the top.
    struct RackBackdrop: View {
        var glow: Color = Theme.led

        var body: some View {
            ZStack {
                Theme.background
                Canvas { context, size in
                    let spacing: CGFloat = 18
                    let dot = Path(ellipseIn: CGRect(x: 0, y: 0, width: 1.6, height: 1.6))
                    var y: CGFloat = 8
                    while y < size.height {
                        var x: CGFloat = 8
                        while x < size.width {
                            context.fill(dot.offsetBy(dx: x, dy: y), with: .color(.white.opacity(0.045)))
                            x += spacing
                        }
                        y += spacing
                    }
                }
                RadialGradient(colors: [glow.opacity(0.16), .clear],
                               center: .top, startRadius: 0, endRadius: 420)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    // MARK: - Surfaces


    // MARK: - Buttons

    /// Cards sink a little under the finger and spring back.
    struct PressableStyle: ButtonStyle {
        /// Cards are `.large` (they sink half as far); round header buttons are `.regular`.
        var size: FeelPress.Size = .large

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .brightness(configuration.isPressed ? -0.04 : 0)
                .feelPressEffect(configuration.isPressed, size: size)
        }
    }

    /// A physical key: raised, with a darker lip underneath that it presses into.
    struct KeycapStyle: ButtonStyle {
        var tint: Color = .white

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(.system(.footnote, design: .monospaced).weight(.semibold))
                .foregroundStyle(tint)
                .frame(minWidth: 34, minHeight: 30)
                .padding(.horizontal, 6)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.shade.opacity(0.9))
                        .offset(y: pressed ? 0 : 2)
                }
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.panelRaised, Theme.panel],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                        }
                }
                .offset(y: pressed ? 2 : 0)
                .feelPressEffect(pressed, sinks: false)
                .contentShape(Rectangle())
        }
    }

    /// A quieter action for lists: green text on a faint green wash, so a column of them
    /// doesn't shout.
    struct TintedButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.led)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Theme.led.opacity(configuration.isPressed ? 0.24 : 0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.led.opacity(0.3), lineWidth: 1))
                .feelPressEffect(configuration.isPressed)
        }
    }

    /// The bright green pill for the one action that matters on a screen.
    struct LEDButtonStyle: ButtonStyle {
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .foregroundStyle(isEnabled ? Color.black : Theme.tertiaryText)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isEnabled ? AnyShapeStyle(Theme.led) : AnyShapeStyle(Theme.panelRaised), in: Capsule())
                .glow(Theme.led, radius: configuration.isPressed ? 4 : 8, active: isEnabled)
                .feelPressEffect(configuration.isPressed)
        }
    }

    // MARK: - Radar

    /// Rings that ripple outward while Racklight looks for computers.
    struct RadarPulse: View {
        var color: Color = Theme.led
        var size: CGFloat = 18
        var active = true

        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            ZStack {
                if active && !reduceMotion {
                    ForEach(0..<2) { ring in
                        Ripple(color: color, delay: Double(ring) * 0.9)
                    }
                }
                Circle()
                    .fill(color)
                    .frame(width: size * 0.36, height: size * 0.36)
                    .glow(color, radius: 4, active: active)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        }

        private struct Ripple: View {
            let color: Color
            let delay: Double
            @State private var expanded = false

            var body: some View {
                Circle()
                    .stroke(color, lineWidth: 1.5)
                    .scaleEffect(expanded ? 1 : 0.3)
                    .opacity(expanded ? 0 : 0.9)
                    .onAppear {
                        withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false).delay(delay)) {
                            expanded = true
                        }
                    }
            }
        }
    }

    /// A sweeping radar screen for the empty state.
    struct RadarScope: View {
        var size: CGFloat = 150

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var angle: Double = 0

        var body: some View {
            ZStack {
                ForEach(1..<4) { ring in
                    Circle()
                        .stroke(Theme.led.opacity(0.18), lineWidth: 1)
                        .frame(width: size * CGFloat(ring) / 3, height: size * CGFloat(ring) / 3)
                }
                Path { path in
                    path.move(to: CGPoint(x: size / 2, y: 0))
                    path.addLine(to: CGPoint(x: size / 2, y: size))
                    path.move(to: CGPoint(x: 0, y: size / 2))
                    path.addLine(to: CGPoint(x: size, y: size / 2))
                }
                .stroke(Theme.led.opacity(0.10), lineWidth: 1)

                if !reduceMotion {
                    Circle()
                        .fill(AngularGradient(colors: [Theme.led.opacity(0.45), Theme.led.opacity(0)],
                                              center: .center,
                                              startAngle: .degrees(0), endAngle: .degrees(100)))
                        .rotationEffect(.degrees(angle))
                        .onAppear {
                            withAnimation(.linear(duration: 2.6).repeatForever(autoreverses: false)) {
                                angle = -360
                            }
                        }
                }

                Image(systemName: "server.rack")
                    .font(.system(size: size * 0.22, weight: .light))
                    .foregroundStyle(Theme.led)
                    .glow(Theme.led, radius: 12)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        }
    }
}

extension View {
    /// A rack bay: dark panel, hairline edge lit from above.
    func bay(cornerRadius: CGFloat = 22, tint: Color? = nil, tintStrength: Double = 0.18) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background {
            ZStack {
                Neon.Theme.panel
                if let tint {
                    RadialGradient(colors: [tint.opacity(tintStrength), .clear],
                                   center: .topLeading, startRadius: 0, endRadius: 220)
                }
            }
            .clipShape(shape)
        }
        .overlay {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)],
                                              startPoint: .top, endPoint: .bottom),
                               lineWidth: 1)
        }
    }

    /// Soft coloured light around a glyph.
    func glow(_ color: Color, radius: CGFloat = 10, active: Bool = true) -> some View {
        shadow(color: active ? color.opacity(0.7) : .clear, radius: radius)
    }
}
