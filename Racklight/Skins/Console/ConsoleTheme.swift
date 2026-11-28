import SwiftUI

/// The "Console" skin: palette, type and building blocks.
enum Console {
    /// Racklight's look: a tactical telemetry terminal. Dead-CRT black, white phosphor
    /// text, square corners, 1px rules between every zone, uppercase mono for all data.
    /// Hazard red is the only accent. Terminal green appears in exactly one place: the
    /// ONLINE indicator.
    enum Theme {
        // MARK: Palette

        static let backgroundUIColor = UIColor(hex: 0x0A0A0A)
        static let background = Color(uiColor: backgroundUIColor)
        /// Slightly lifted cell, for pressed states and inputs.
        static let cell = Color(hex: 0x121212)
        /// The colour of every rule and grid line.
        static let rule = Color(hex: 0x2A2A2A)
        static let ruleStrong = Color(hex: 0x4A4A4A)

        static let phosphor = Color(hex: 0xEAEAEA)
        static let dim = Color(hex: 0x8A8A8A)
        static let faint = Color(hex: 0x555555)

        static let hazard = Color(hex: 0xFF2A2A)
        /// Reserved for the ONLINE indicator. Use nowhere else.
        static let terminalGreen = Color(hex: 0x4AF626)

        // MARK: Motion

        /// Mechanical: fast, no bounce, no overshoot.
        // Motion comes from the app's one feel (Feel.swift); the skin only names its uses.
        static var snap: Animation { Feel.swap }
        static var reveal: Animation { Feel.panel }

        /// `U-01`, `U-02`… for the nth saved machine.
        static func unitID(_ index: Int) -> String {
            String(format: "U-%02d", index + 1)
        }
    }

    // MARK: - Type






    // MARK: - Backdrop

    /// The dead CRT: near-black with faint horizontal scanlines.
    struct ScanlineBackdrop: View {
        var body: some View {
            ZStack {
                Theme.background
                Canvas { context, size in
                    var y: CGFloat = 0
                    while y < size.height {
                        context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                                     with: .color(.white.opacity(0.022)))
                        y += 3
                    }
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    // MARK: - Structure

    /// A full-width 1px rule.
    struct Rule: View {
        var color: Color = Theme.rule
        var weight: CGFloat = 1

        var body: some View {
            Rectangle().fill(color).frame(height: weight).accessibilityHidden(true)
        }
    }


    /// `[ LABEL ]` with an optional trailing readout, then a rule. Heads every zone.
    struct ZoneLabel: View {
        let label: String
        var readout: String?

        var body: some View {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Text("[ \(label) ]").telemetry(.caption, weight: .semibold)
                        .foregroundStyle(Theme.phosphor)
                    Spacer(minLength: 8)
                    if let readout {
                        Text(readout).telemetry(.caption2)
                            .foregroundStyle(Theme.dim)
                            .contentTransition(.numericText())
                    }
                }
                Rule(color: Theme.ruleStrong)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    /// A block cursor that blinks, for anything in progress.
    struct BlinkCursor: View {
        var color: Color = Theme.phosphor

        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            if reduceMotion {
                block(on: true)
            } else {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    block(on: Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0)
                }
            }
        }

        private func block(on: Bool) -> some View {
            Rectangle().fill(color.opacity(on ? 1 : 0)).frame(width: 7, height: 12)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Buttons

    /// Square cells press flat: no scale, just a lifted fill.
    struct CellPressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background(configuration.isPressed ? Theme.cell : Theme.background)
                .feelPressEffect(configuration.isPressed, size: .large, sinks: false)
        }
    }

    /// Solid phosphor block, black text, uppercase mono: the one command that matters.
    struct CommandButtonStyle: ButtonStyle {
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.data(.footnote, weight: .bold))
                .tracking(1.2)
                .textCase(.uppercase)
                .foregroundStyle(isEnabled ? (configuration.isPressed ? Theme.phosphor : Theme.background) : Theme.faint)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(isEnabled ? (configuration.isPressed ? Theme.background : Theme.phosphor) : Theme.cell)
                .compartment(isEnabled ? Theme.phosphor : Theme.rule)
                .feelPressEffect(configuration.isPressed, sinks: false)
        }
    }

    /// Outlined, uppercase mono. Inverts while pressed.
    struct OutlineButtonStyle: ButtonStyle {
        var tint: Color = Theme.phosphor

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.data(.caption, weight: .semibold))
                .tracking(1)
                .textCase(.uppercase)
                .foregroundStyle(configuration.isPressed ? Theme.background : tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(configuration.isPressed ? tint : .clear)
                .compartment(tint)
                .feelPressEffect(configuration.isPressed, sinks: false)
        }
    }

    /// A terminal key: square, ruled, mono label.
    struct KeyStyle: ButtonStyle {
        var tint: Color = Theme.phosphor

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.data(.footnote, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(configuration.isPressed ? Theme.background : tint)
                .frame(minWidth: 36, minHeight: 32)
                .padding(.horizontal, 4)
                .background(configuration.isPressed ? tint : Theme.background)
                .compartment(Theme.ruleStrong)
                .feelPressEffect(configuration.isPressed, sinks: false)
                .contentShape(Rectangle())
        }
    }

    // MARK: - Scanner

    /// Empty-state reticle: a square frame, crosshairs, range rings, and one sweep line.
    struct Reticle: View {
        var size: CGFloat = 150

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var angle: Double = 0

        var body: some View {
            ZStack {
                Rectangle().strokeBorder(Theme.rule, lineWidth: 1)
                ForEach(1..<3) { ring in
                    Circle().stroke(Theme.rule, lineWidth: 1)
                        .frame(width: size * CGFloat(ring) / 2.4, height: size * CGFloat(ring) / 2.4)
                }
                Path { path in
                    path.move(to: CGPoint(x: size / 2, y: 0)); path.addLine(to: CGPoint(x: size / 2, y: size))
                    path.move(to: CGPoint(x: 0, y: size / 2)); path.addLine(to: CGPoint(x: size, y: size / 2))
                }
                .stroke(Theme.ruleStrong, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                if !reduceMotion {
                    Path { path in
                        path.move(to: CGPoint(x: size / 2, y: size / 2))
                        path.addLine(to: CGPoint(x: size / 2 + size * 0.42, y: size / 2))
                    }
                    .stroke(Theme.hazard, lineWidth: 1)
                    .frame(width: size, height: size)
                    .rotationEffect(.degrees(angle))
                    .onAppear {
                        withAnimation(.linear(duration: 3).repeatForever(autoreverses: false)) { angle = 360 }
                    }
                }
                Rectangle().fill(Theme.phosphor).frame(width: 5, height: 5)
            }
            .frame(width: size, height: size)
            .cornerMarks()
            .accessibilityHidden(true)
        }
    }
}

extension Font {
    /// Structural headers: heavy grotesque, set tight and uppercase by the caller.
    static func macro(_ size: CGFloat) -> Font {
        .system(size: size, weight: .black)
    }

    /// Telemetry: SF Mono, small. Pair with `.telemetry()` for case and tracking.
    static func data(_ style: Font.TextStyle = .caption, weight: Font.Weight = .medium) -> Font {
        .system(style, design: .monospaced).weight(weight)
    }
}

extension Text {
    /// Uppercase mono with typewriter spacing.
    func telemetry(_ style: Font.TextStyle = .caption, weight: Font.Weight = .medium) -> some View {
        font(.data(style, weight: weight))
            .tracking(1)
            .textCase(.uppercase)
    }

    /// Heavy, uppercase, tracked tight so the letters form a block.
    func macro(_ size: CGFloat) -> some View {
        font(.macro(size))
            .tracking(-size * 0.045)
            .textCase(.uppercase)
    }
}

extension View {
    /// A square compartment with a 1px rule around it.
    func compartment(_ color: Color = Console.Theme.rule, width: CGFloat = 1) -> some View {
        overlay(Rectangle().strokeBorder(color, lineWidth: width))
    }

    /// Small `+` registration marks at the four corners, like a blueprint.
    func cornerMarks(_ color: Color = Console.Theme.dim) -> some View {
        overlay {
            GeometryReader { proxy in
                let w = proxy.size.width, h = proxy.size.height
                Path { path in
                    for (x, y) in [(0.0, 0.0), (w, 0), (0, h), (w, h)] {
                        path.move(to: CGPoint(x: x - 4, y: y)); path.addLine(to: CGPoint(x: x + 4, y: y))
                        path.move(to: CGPoint(x: x, y: y - 4)); path.addLine(to: CGPoint(x: x, y: y + 4))
                    }
                }
                .stroke(color, lineWidth: 1)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
