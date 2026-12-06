import SwiftUI

/// The looks Racklight can wear. Each one is a complete set of views in its own
/// namespace (`Neon`, `Paper`, `Console`, `Modular`, `Pop`); this type picks between them.
enum Skin: String, CaseIterable, Identifiable {
    case neon, paper, console, modular, pop, hello

    static let storageKey = "appearance.skin"
    static let `default` = Skin.console

    var id: String { rawValue }

    var name: String {
        switch self {
        case .neon: "Night Rack"
        case .paper: "Paper"
        case .console: "Console"
        case .modular: "Modular"
        case .pop: "Pop"
        case .hello: "Hello"
        }
    }

    var summary: String {
        switch self {
        case .neon: "Dark bays, glowing status lights, a colour for every machine."
        case .paper: "Warm off-white, serif headings, quiet pastel status."
        case .console: "Terminal black, heavy capitals, red for alerts."
        case .modular: "Every machine a hardware module: brushed metal, screws, a gauge for each link."
        case .pop: "Bright colours, thick outlines, chunky buttons you push into the page."
        case .hello: "Plain and quiet, with a face on every computer that shows how it's doing."
        }
    }

    var colorScheme: ColorScheme {
        switch self {
        case .paper, .pop, .hello: .light
        case .neon, .console, .modular: .dark
        }
    }

    var tint: Color {
        switch self {
        case .neon: Neon.Theme.led
        case .paper: Paper.Theme.ink
        case .console: Console.Theme.phosphor
        case .modular: Modular.Theme.amber
        case .pop: Pop.Theme.ink
        case .hello: Hello.Theme.blue
        }
    }

    /// Behind the remote screen, outside the framebuffer.
    var backgroundUIColor: UIColor {
        switch self {
        case .neon: Neon.Theme.backgroundUIColor
        case .paper: Paper.Theme.backgroundUIColor
        case .console: Console.Theme.backgroundUIColor
        case .modular: Modular.Theme.backgroundUIColor
        case .pop: Pop.Theme.backgroundUIColor
        case .hello: Hello.Theme.backgroundUIColor
        }
    }

    var background: Color { Color(uiColor: backgroundUIColor) }
}

extension EnvironmentValues {
    /// The look in use. `RootView` sets it from the saved setting.
    @Entry var skin: Skin = .default
}

// MARK: - Home screen contract

/// Everything a skin's home screen shows, and what it can ask for. The home
/// screens only lay this out; connecting, saving and discovery live in
/// `MachineListView`.
struct HomeModel {
    let machines: [Machine]
    let status: (Machine) -> MachineStore.Status
    let nearby: [BonjourBrowser.Service]
    let isBrowsing: Bool
    let browseFailure: String?
    let lastError: String?
    let connectingID: Machine.ID?

    /// Tapping a machine: connects. Trackpad, screen and controls are pages there.
    let open: (Machine) -> Void
    /// Same as tapping (the long-press menu).
    let connect: (Machine) -> Void
    /// Controls without the screen, over Remote Login only.
    let showControls: (Machine) -> Void
    /// A terminal on the computer, over SSH.
    let openTerminal: (Machine) -> Void
    let edit: (Machine) -> Void
    let remove: (Machine) -> Void
    let add: (BonjourBrowser.Service) -> Void
    let addManually: () -> Void
    let dismissError: () -> Void
    let openSettings: () -> Void

    /// Status per saved machine, keyed by machine so strips animate the right light.
    var statuses: [UnitStatus] { machines.map { UnitStatus(id: $0.id, status: status($0)) } }
    var isEmpty: Bool { machines.isEmpty && nearby.isEmpty }
}

/// One saved machine's reachability, with the machine's ID as stable identity.
struct UnitStatus: Identifiable, Equatable {
    let id: Machine.ID
    let status: MachineStore.Status
}

/// Long-press menu on a machine, the same in every skin.
struct MachineMenu: View {
    let machine: Machine
    let model: HomeModel

    var body: some View {
        Button { model.connect(machine) } label: {
            Label("Connect", systemImage: "play.display")
        }
        if machine.kind == .mac {
            Button { model.showControls(machine) } label: {
                Label("Controls only", systemImage: "slider.horizontal.below.rectangle")
            }
        }
        Button { model.openTerminal(machine) } label: {
            Label("Terminal", systemImage: "apple.terminal")
        }
        Button { model.edit(machine) } label: {
            Label("Edit", systemImage: "pencil")
        }
        Button(role: .destructive) { model.remove(machine) } label: {
            Label("Remove", systemImage: "trash")
        }
    }
}

/// Grid columns for machine tiles: one column at accessibility text sizes so
/// names don't truncate, bigger tiles on iPad.
func homeColumns(typeSize: DynamicTypeSize, sizeClass: UserInterfaceSizeClass?, spacing: CGFloat) -> [GridItem] {
    if typeSize.isAccessibilitySize { return [GridItem(.flexible())] }
    let minimum: CGFloat = sizeClass == .regular ? 210 : 158
    return [GridItem(.adaptive(minimum: minimum), spacing: spacing)]
}

// MARK: - Colour helpers

extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

// MARK: - Shared pieces that change with the skin

/// Remote control-bar keys in the current skin's style.
struct SkinKeyStyle: ButtonStyle {
    let skin: Skin
    var destructive = false

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        switch skin {
        case .neon:
            Neon.KeycapStyle(tint: destructive ? Neon.Theme.alert : .white).makeBody(configuration: configuration)
        case .paper:
            Paper.KeyStyle(tint: destructive ? Paper.Theme.red.text : Paper.Theme.ink).makeBody(configuration: configuration)
        case .console:
            Console.KeyStyle(tint: destructive ? Console.Theme.hazard : Console.Theme.phosphor).makeBody(configuration: configuration)
        case .modular:
            Modular.KeyStyle(labelColor: destructive ? Modular.Theme.ledRed : Modular.Theme.ink).makeBody(configuration: configuration)
        case .pop:
            Pop.KeyStyle(fill: destructive ? Pop.Theme.tomato : Pop.Theme.paper).makeBody(configuration: configuration)
        case .hello:
            Hello.KeyStyle(tint: destructive ? Hello.Theme.red : Hello.Theme.ink).makeBody(configuration: configuration)
        }
    }
}

/// The main action button ("Add and connect") in the current skin's style.
struct SkinPrimaryStyle: ButtonStyle {
    let skin: Skin

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        switch skin {
        case .neon: Neon.LEDButtonStyle().makeBody(configuration: configuration)
        case .paper: Paper.PrimaryButtonStyle().makeBody(configuration: configuration)
        case .console: Console.CommandButtonStyle().makeBody(configuration: configuration)
        case .modular: Modular.PrimaryButtonStyle().makeBody(configuration: configuration)
        case .pop: Pop.PrimaryButtonStyle().makeBody(configuration: configuration)
        case .hello: Hello.PrimaryButtonStyle().makeBody(configuration: configuration)
        }
    }
}

extension Skin {
    /// The full-screen background each skin draws behind its content.
    @ViewBuilder
    func backdrop(seed: String = "") -> some View {
        switch self {
        case .neon: Neon.RackBackdrop(glow: seed.isEmpty ? Neon.Theme.led : Neon.Theme.accent(for: seed))
        case .paper: Paper.PaperBackdrop()
        case .console: Console.ScanlineBackdrop()
        case .modular: Modular.Backdrop()
        case .pop: Pop.Backdrop()
        case .hello: Hello.Backdrop()
        }
    }

    @ViewBuilder
    func editorHero(_ machine: Machine) -> some View {
        switch self {
        case .neon: Neon.EditorHero(machine: machine)
        case .paper: Paper.EditorHero(machine: machine)
        case .console: Console.EditorHero(machine: machine)
        case .modular: Modular.EditorHero(machine: machine)
        case .pop: Pop.EditorHero(machine: machine)
        case .hello: Hello.EditorHero(machine: machine)
        }
    }

    @ViewBuilder
    func editorHeader(_ text: String) -> some View {
        switch self {
        case .console: Text("[ \(text) ]").telemetry(.caption2, weight: .semibold)
        case .modular: Text(text).font(Modular.silkscreen(12, weight: .bold)).tracking(1.5).textCase(.uppercase)
        case .pop: Text(text).font(Pop.rounded(14, weight: .heavy)).textCase(nil)
        case .hello: Text(text).font(Hello.rounded(14)).textCase(nil)
        case .neon, .paper: Text(text)
        }
    }

    /// Console draws form rows as bare lines; the others keep the system rows.
    var editorRowBackground: Color? {
        self == .console ? .clear : nil
    }

    /// Sheets match the skin's corners: square for Console, the system's otherwise.
    var sheetCornerRadius: CGFloat? {
        self == .console ? 0 : nil
    }

    var toggleTint: Color {
        switch self {
        case .neon: Neon.Theme.led
        case .paper: Paper.Theme.ink
        case .console: Console.Theme.dim
        case .modular: Modular.Theme.amber
        case .pop: Pop.Theme.mint
        case .hello: Hello.Theme.blue
        }
    }

    @ViewBuilder
    func connectingCard(name: String, onCancel: @escaping () -> Void) -> some View {
        switch self {
        case .neon: Neon.ConnectingCard(name: name, onCancel: onCancel)
        case .paper: Paper.ConnectingCard(name: name, onCancel: onCancel)
        case .console: Console.ConnectingCard(name: name, onCancel: onCancel)
        case .modular: Modular.ConnectingCard(name: name, onCancel: onCancel)
        case .pop: Pop.ConnectingCard(name: name, onCancel: onCancel)
        case .hello: Hello.ConnectingCard(name: name, onCancel: onCancel)
        }
    }

    /// The remote control bar's container shape and fill.
    @ViewBuilder
    var controlBarBackground: some View {
        switch self {
        case .neon:
            Capsule()
                .fill(Neon.Theme.background.opacity(0.82))
                .overlay(Capsule().strokeBorder(Neon.Theme.edge, lineWidth: 1))
                .shadow(color: Neon.Theme.shade.opacity(0.6), radius: 12, y: 4)
        case .paper:
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Paper.Theme.surface.opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Paper.Theme.border, lineWidth: 1))
        case .console:
            Rectangle()
                .fill(Console.Theme.background)
                .overlay(Rectangle().strokeBorder(Console.Theme.ruleStrong, lineWidth: 1))
        case .modular:
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Modular.Theme.rail)
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Modular.Theme.railEdge, lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 8, y: 3)
        case .pop:
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Pop.Theme.background)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Pop.Theme.ink, lineWidth: Pop.Theme.outline))
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Pop.Theme.ink).offset(x: 4, y: 4))
        case .hello:
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Hello.Theme.surface)
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Hello.Theme.ink, lineWidth: Hello.Theme.line))
        }
    }

    /// One saved machine as a tile, for the appearance previews.
    @ViewBuilder
    func sampleTile(_ machine: Machine, unit: String, status: MachineStore.Status) -> some View {
        switch self {
        case .neon: Neon.MachineTile(machine: machine, status: status, isConnecting: false)
        case .paper: Paper.MachineTile(machine: machine, status: status, isConnecting: false)
        case .console:
            // Console cells get their fill and rules from the grid; add them here.
            Console.MachineTile(machine: machine, unit: unit, status: status, isConnecting: false)
                .background(Console.Theme.background)
                .overlay(Rectangle().stroke(Console.Theme.rule, lineWidth: 1))
        case .modular:
            Modular.MachineTile(machine: machine, slot: unit.replacingOccurrences(of: "U-", with: "Slot "),
                                status: status, isConnecting: false)
        case .pop:
            // Pop's hard shadow is drawn by its press style; add it here.
            Pop.MachineTile(machine: machine, status: status, isConnecting: false)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Pop.Theme.ink).offset(x: 5, y: 5))
        case .hello: Hello.MachineTile(machine: machine, status: status, isConnecting: false)
        }
    }
}

// MARK: - Palette for shared screens

/// Colours and type for the screens every skin shares (the machine panel, the
/// trackpad). Each skin keeps its own home screen; these borrow its look.
struct SkinPalette {
    var background: Color
    var surface: Color
    var stroke: Color
    var strokeWidth: CGFloat = 1
    var text: Color
    var secondary: Color
    var accent: Color
    var onAccent: Color
    var danger: Color
    var radius: CGFloat
    /// Pop's offset black shadow.
    var hardShadow = false
    var titleFont: Font
    var labelFont: Font
    var uppercaseLabels = false
    var monoFont: Font = .system(.caption, design: .monospaced)
}

extension Skin {
    var palette: SkinPalette {
        switch self {
        case .neon:
            SkinPalette(background: Neon.Theme.background, surface: Neon.Theme.panel, stroke: Neon.Theme.edge,
                        text: .white, secondary: Neon.Theme.secondaryText, accent: Neon.Theme.led, onAccent: .black,
                        danger: Neon.Theme.alert, radius: 20,
                        titleFont: .system(.title2, design: .rounded).weight(.bold),
                        labelFont: .system(.subheadline, design: .rounded).weight(.semibold))
        case .paper:
            SkinPalette(background: Paper.Theme.background, surface: Paper.Theme.surface, stroke: Paper.Theme.border,
                        text: Paper.Theme.ink, secondary: Paper.Theme.muted, accent: Paper.Theme.ink, onAccent: .white,
                        danger: Paper.Theme.red.text, radius: 12,
                        titleFont: .editorial(.title2), labelFont: .subheadline.weight(.semibold))
        case .console:
            SkinPalette(background: Console.Theme.background, surface: Console.Theme.cell, stroke: Console.Theme.ruleStrong,
                        text: Console.Theme.phosphor, secondary: Console.Theme.dim, accent: Console.Theme.phosphor,
                        onAccent: Console.Theme.background, danger: Console.Theme.hazard, radius: 0,
                        titleFont: .macro(26), labelFont: .data(.caption, weight: .bold), uppercaseLabels: true)
        case .modular:
            SkinPalette(background: Modular.Theme.background, surface: Modular.Theme.rail, stroke: Modular.Theme.railEdge,
                        text: Color(hex: 0xE8E9EC), secondary: Modular.Theme.label, accent: Modular.Theme.amber,
                        onAccent: .black, danger: Modular.Theme.ledRed, radius: 6,
                        titleFont: Modular.silkscreen(26, weight: .black), labelFont: Modular.silkscreen(13),
                        uppercaseLabels: true)
        case .pop:
            SkinPalette(background: Pop.Theme.background, surface: Pop.Theme.paper, stroke: Pop.Theme.ink,
                        strokeWidth: Pop.Theme.outline, text: Pop.Theme.ink, secondary: Pop.Theme.muted,
                        accent: Pop.Theme.lemon, onAccent: Pop.Theme.ink, danger: Pop.Theme.tomato, radius: 18,
                        hardShadow: true, titleFont: Pop.rounded(26, weight: .black), labelFont: Pop.rounded(15))
        case .hello:
            SkinPalette(background: Hello.Theme.background, surface: Hello.Theme.surface, stroke: Hello.Theme.ink,
                        strokeWidth: Hello.Theme.line, text: Hello.Theme.ink, secondary: Hello.Theme.muted,
                        accent: Hello.Theme.blue, onAccent: .white, danger: Hello.Theme.red, radius: Hello.Theme.radius,
                        titleFont: Hello.rounded(26, weight: .bold), labelFont: Hello.rounded(15))
        }
    }
}

extension View {
    /// A card in the skin's look: its surface, edge, corner and (for Pop) hard shadow.
    func paletteCard(_ p: SkinPalette, fill: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: p.radius, style: .continuous)
        return background(fill ?? p.surface, in: shape)
            .overlay(shape.strokeBorder(p.stroke, lineWidth: p.strokeWidth))
            .background {
                if p.hardShadow { shape.fill(p.stroke).offset(x: 4, y: 4) }
            }
    }
}

/// A big square-ish action in the skin's look (Screen, Trackpad, power buttons).
struct PaletteTileButtonStyle: ButtonStyle {
    let palette: SkinPalette
    var filled = false
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        Tile(configuration: configuration, palette: palette, filled: filled, tint: tint)
    }

    // A view, so it can read whether the button is enabled.
    private struct Tile: View {
        let configuration: ButtonStyleConfiguration
        let palette: SkinPalette
        let filled: Bool
        let tint: Color?
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            content.opacity(isEnabled ? 1 : 0.45)
        }

        private var content: some View {
        configuration.label
            .font(palette.labelFont)
            .textCase(palette.uppercaseLabels ? .uppercase : nil)
            .foregroundStyle(filled ? palette.onAccent : (tint ?? palette.text))
            .frame(maxWidth: .infinity, minHeight: 64)
            .paletteCard(palette, fill: filled ? palette.accent : palette.surface)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .feelPressEffect(configuration.isPressed)
            .contentShape(Rectangle())
        }
    }
}

/// A computer's icon in headers (the Dashboard, the machine panel). Hello draws
/// the computer's face instead, in the mood its status calls for.
struct MachineBadge: View {
    let symbol: String
    var size: CGFloat = 52
    var mood: Hello.Mood = .happy

    @Environment(\.skin) private var skin

    var body: some View {
        if skin == .hello {
            Hello.Face(mood: mood, shell: Hello.Shell(symbol: symbol), size: size * 0.92)
                .frame(width: size, height: size)
        } else {
            let p = skin.palette
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .medium))
                .foregroundStyle(p.onAccent)
                .frame(width: size, height: size)
                .paletteCard(p, fill: p.accent)
        }
    }
}
