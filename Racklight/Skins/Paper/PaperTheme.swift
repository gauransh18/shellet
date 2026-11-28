import SwiftUI

/// The "Paper" skin: palette, type and building blocks.
enum Paper {
    /// Racklight's look: a quiet, document-like workspace. Warm off-white paper, white
    /// cards with hairline borders, near-black ink, and colour only where it means
    /// something (status, and a pale tint per machine).
    enum Theme {
        // MARK: Palette

        static let backgroundUIColor = UIColor(hex: 0xF7F6F3)
        /// Warm bone canvas behind everything.
        static let background = Color(uiColor: backgroundUIColor)
        static let surface = Color.white
        static let surfaceSunken = Color(hex: 0xF9F9F8)
        static let border = Color(hex: 0xEAEAEA)
        static let borderStrong = Color(hex: 0xD6D5D1)

        static let ink = Color(hex: 0x111111)
        static let inkPressed = Color(hex: 0x333333)
        static let body = Color(hex: 0x2F3437)
        static let muted = Color(hex: 0x787774)
        static let faint = Color(hex: 0xA5A4A0)

        /// Washed-out pastel background with a darker text colour of the same hue.
        struct Pastel: Equatable {
            let fill: Color
            let text: Color
        }

        static let green = Pastel(fill: Color(hex: 0xEDF3EC), text: Color(hex: 0x346538))
        static let blue = Pastel(fill: Color(hex: 0xE1F3FE), text: Color(hex: 0x1F6C9F))
        static let red = Pastel(fill: Color(hex: 0xFDEBEC), text: Color(hex: 0x9F2F2D))
        static let yellow = Pastel(fill: Color(hex: 0xFBF3DB), text: Color(hex: 0x956400))
        static let neutral = Pastel(fill: Color(hex: 0xF1F1EF), text: Color(hex: 0x787774))
        static let purple = Pastel(fill: Color(hex: 0xF1ECF7), text: Color(hex: 0x6B4C9A))
        static let orange = Pastel(fill: Color(hex: 0xFAEDE3), text: Color(hex: 0x9A5420))

        /// A stable pale tint for a machine, from its name, so each card is easy to spot.
        /// Red is left out: it means an error. `String.hashValue` changes every launch,
        /// so this uses FNV-1a with a final mix.
        static func pastel(for seed: String) -> Pastel {
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in seed.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x100_0000_01b3
            }
            hash ^= hash >> 33
            hash = hash &* 0xff51_afd7_ed55_8ccd
            hash ^= hash >> 33
            let tints = [blue, green, yellow, purple, orange]
            return tints[Int(hash % UInt64(tints.count))]
        }

        // MARK: Motion

        /// Things arriving: quick start, long soft landing.
        // Motion comes from the app's one feel (Feel.swift); the skin only names its uses.
        static var reveal: Animation { Feel.panel }
        /// State changes: critically damped, no bounce.
        static var settle: Animation { Feel.pop }
    }

    // MARK: - Type





    // MARK: - Backdrop

    /// The paper: warm off-white, a barely-there dot grid, and a soft warm light from
    /// the top so the page doesn't feel flat.
    struct PaperBackdrop: View {
        var body: some View {
            ZStack {
                Theme.background
                Canvas { context, size in
                    let spacing: CGFloat = 20
                    let dot = Path(ellipseIn: CGRect(x: 0, y: 0, width: 1.4, height: 1.4))
                    var y: CGFloat = 10
                    while y < size.height {
                        var x: CGFloat = 10
                        while x < size.width {
                            context.fill(dot.offsetBy(dx: x, dy: y), with: .color(.black.opacity(0.05)))
                            x += spacing
                        }
                        y += spacing
                    }
                }
                RadialGradient(colors: [Color(hex: 0xFFFDF8), Color(hex: 0xFFFDF8).opacity(0)],
                               center: .top, startRadius: 0, endRadius: 380)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    // MARK: - Surfaces


    /// A machine glyph on its pale tint.
    struct GlyphTile: View {
        let symbol: String
        let tint: Theme.Pastel
        var size: CGFloat = 40
        var dimmed = false

        var body: some View {
            Image(systemName: symbol)
                .font(.system(size: size * 0.45, weight: .medium))
                .foregroundStyle(dimmed ? Theme.faint : tint.text)
                .frame(width: size, height: size)
                .background(dimmed ? Theme.neutral.fill : tint.fill,
                            in: RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
        }
    }

    /// Small uppercase pill on a pastel: ONLINE, OFFLINE, CHECKING.
    struct StatusBadge: View {
        let text: String
        let tint: Theme.Pastel

        var body: some View {
            Text(text)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(tint.text)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(tint.fill, in: Capsule())
        }
    }

    // MARK: - Buttons

    /// Cards give a little under the finger.
    struct PressableStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .feelPressEffect(configuration.isPressed, size: .large)
        }
    }

    /// Solid ink, white text, slightly rounded. The one action that matters on a screen.
    struct PrimaryButtonStyle: ButtonStyle {
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isEnabled ? Color.white : Theme.faint)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(isEnabled ? (configuration.isPressed ? Theme.inkPressed : Theme.ink) : Theme.border,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .feelPressEffect(configuration.isPressed)
        }
    }

    /// White with a hairline border: for repeated, lower-stakes actions like "Add".
    struct SecondaryButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(configuration.isPressed ? Theme.surfaceSunken : Theme.surface,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                .feelPressEffect(configuration.isPressed)
        }
    }

    /// A keyboard key, like a `<kbd>`: bone fill, hairline border, monospaced label.
    struct KeyStyle: ButtonStyle {
        var tint: Color = Theme.ink

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.meta(.footnote, weight: .medium))
                .foregroundStyle(tint)
                .frame(minWidth: 34, minHeight: 30)
                .padding(.horizontal, 6)
                .background(configuration.isPressed ? Theme.border : Theme.background,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                .feelPressEffect(configuration.isPressed)
                .contentShape(Rectangle())
        }
    }

    // MARK: - Activity

    /// An ink dot with a ring that spreads out while Racklight is looking or connecting.
    struct PulseDot: View {
        var size: CGFloat = 14
        var active = true

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var spread = false

        var body: some View {
            ZStack {
                if active && !reduceMotion {
                    Circle()
                        .stroke(Theme.muted, lineWidth: 1)
                        .scaleEffect(spread ? 1 : 0.35)
                        .opacity(spread ? 0 : 0.8)
                        .onAppear {
                            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { spread = true }
                        }
                }
                Circle()
                    .fill(active ? Theme.ink : Theme.faint)
                    .frame(width: size * 0.36, height: size * 0.36)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        }
    }

    /// A line-drawn radar for the empty state: hairline rings and one slow sweeping line.
    struct RadarScope: View {
        var size: CGFloat = 150

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var angle: Double = 0

        var body: some View {
            ZStack {
                ForEach(1..<4) { ring in
                    Circle()
                        .stroke(Theme.borderStrong, lineWidth: 1)
                        .frame(width: size * CGFloat(ring) / 3, height: size * CGFloat(ring) / 3)
                }
                if !reduceMotion {
                    Path { path in
                        path.move(to: CGPoint(x: size / 2, y: size / 2))
                        path.addLine(to: CGPoint(x: size, y: size / 2))
                    }
                    .stroke(Theme.ink.opacity(0.35), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(angle))
                    .onAppear {
                        withAnimation(.linear(duration: 4).repeatForever(autoreverses: false)) { angle = 360 }
                    }
                }
                Image(systemName: "server.rack")
                    .font(.system(size: size * 0.18, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .frame(width: size * 0.36, height: size * 0.36)
                    .card(cornerRadius: 10)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        }
    }
}

extension Font {
    /// New York, the system serif, for headings.
    static func editorial(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .serif).weight(weight)
    }

    /// SF Mono for addresses, latency and other machine facts.
    static func meta(_ style: Font.TextStyle = .caption, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .monospaced).weight(weight)
    }
}

extension View {
    /// A white card with a hairline border. No shadow.
    func card(cornerRadius: CGFloat = 12, border: Color = Paper.Theme.border) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background(Paper.Theme.surface, in: shape)
            .overlay(shape.strokeBorder(border, lineWidth: 1))
    }
}
