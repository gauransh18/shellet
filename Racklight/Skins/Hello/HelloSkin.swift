import SwiftUI

/// The "Hello" skin: plain off-white, one line weight, one bright blue, and a face
/// on every computer that shows how it's doing. A computer that answers quickly
/// smiles, a slow one looks flat, one that can't be reached closes its eyes, one
/// being checked looks around, and one you're connecting to is wide-eyed.
enum Hello {
    enum Theme {
        static let backgroundUIColor = UIColor(hex: 0xF6F5F1)
        static let background = Color(uiColor: backgroundUIColor)
        static let surface = Color.white
        static let ink = Color(hex: 0x16161A)
        static let muted = Color(hex: 0x16161A).opacity(0.55)
        static let faint = Color(hex: 0x16161A).opacity(0.08)
        static let blue = Color(hex: 0x2F5BFF)
        static let red = Color(hex: 0xE5484D)
        static let away = Color(hex: 0xECEAE4)

        /// The one line weight everything is drawn with.
        static let line: CGFloat = 1.5
        static let radius: CGFloat = 20

        static var settle: Animation { Feel.pop }
    }

    static func rounded(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    // MARK: - Faces

    /// How a face looks. Each status maps to one.
    enum Mood: Equatable {
        /// Online and quick.
        case happy
        /// Online but slow (over 80 ms).
        case flat
        /// Can't be reached.
        case away
        /// Being checked.
        case looking
        /// Being connected to.
        case excited
        /// Found nearby, not added yet.
        case curious

        init(_ status: MachineStore.Status, connecting: Bool = false) {
            if connecting { self = .excited; return }
            switch status {
            case .online(let ms): self = ms > 80 ? .flat : .happy
            case .offline: self = .away
            case .unknown: self = .looking
            }
        }
    }

    /// The shape of the computer the face is drawn on.
    enum Shell {
        case laptop, desktop, box

        init(symbol: String) {
            if symbol.contains("laptop") { self = .laptop }
            else if symbol.contains("macmini") || symbol.contains("server") || symbol.contains("cpu")
                        || symbol.contains("rack") || symbol.contains("macstudio") { self = .box }
            else { self = .desktop }
        }
    }

    /// A smile (positive), a flat line (0) or a frown (negative), animatable.
    struct Mouth: Shape {
        var curve: CGFloat

        var animatableData: CGFloat {
            get { curve }
            set { curve = newValue }
        }

        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY),
                              control: CGPoint(x: rect.midX, y: rect.midY + curve * rect.height))
            return path
        }
    }

    /// A computer with a face. `size` is the width of its screen.
    struct Face: View {
        let mood: Mood
        var shell: Shell = .desktop
        var size: CGFloat = 56
        var fill: Color = Theme.surface

        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let screen = RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
            VStack(spacing: 0) {
                ZStack {
                    screen.fill(mood == .away ? Theme.away : fill)
                    screen.strokeBorder(Theme.ink, lineWidth: Theme.line)
                    features
                }
                .frame(width: size, height: size * 0.72)
                stand
            }
            .animation(reduceMotion ? Feel.reduced : Theme.settle, value: mood)
            .accessibilityHidden(true)
        }

        @ViewBuilder private var stand: some View {
            switch shell {
            case .laptop:
                Capsule()
                    .fill(Theme.ink)
                    .frame(width: size * 1.18, height: Theme.line * 1.6)
                    .padding(.top, 1)
            case .desktop:
                VStack(spacing: 0) {
                    Rectangle().fill(Theme.ink).frame(width: Theme.line, height: size * 0.1)
                    Capsule().fill(Theme.ink).frame(width: size * 0.36, height: Theme.line * 1.4)
                }
            case .box:
                Color.clear.frame(width: size, height: Theme.line)
            }
        }

        @ViewBuilder private var features: some View {
            // Only looking and excited faces move: they say "something is happening".
            if (mood == .looking || mood == .excited) && !reduceMotion {
                let step = mood == .looking ? 0.9 : 0.45
                TimelineView(.periodic(from: .now, by: step)) { context in
                    let tick = Int(context.date.timeIntervalSinceReferenceDate / step)
                    features(glance: mood == .looking ? (tick % 2 == 0 ? -1 : 1) : 0,
                             hop: mood == .excited ? (tick % 2 == 0 ? -1 : 0) : 0)
                        .animation(.spring(duration: 0.35, bounce: 0.3), value: tick)
                }
            } else {
                features(glance: 0, hop: 0)
            }
        }

        private func features(glance: CGFloat, hop: CGFloat) -> some View {
            VStack(spacing: size * 0.09) {
                HStack(spacing: size * 0.22) {
                    eye
                    eye
                }
                .offset(x: glance * size * 0.07)
                mouth
            }
            .offset(y: hop * size * 0.04)
        }

        private var eye: some View {
            let open: CGFloat = switch mood {
            case .away: Theme.line
            case .excited: size * 0.16
            case .curious: size * 0.1
            default: size * 0.13
            }
            return Capsule()
                .fill(Theme.ink)
                .frame(width: mood == .excited ? size * 0.1 : size * 0.075, height: open)
        }

        @ViewBuilder private var mouth: some View {
            let width = size * (mood == .excited ? 0.12 : 0.26)
            let height = size * 0.12
            if mood == .excited {
                Circle()
                    .strokeBorder(Theme.ink, lineWidth: Theme.line)
                    .frame(width: width, height: width)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Mouth(curve: curve)
                    .stroke(Theme.ink, style: StrokeStyle(lineWidth: Theme.line, lineCap: .round))
                    .frame(width: mood == .away || mood == .curious ? width * 0.6 : width, height: height)
                    .rotationEffect(.degrees(mood == .curious ? -10 : 0))
            }
        }

        private var curve: CGFloat {
            switch mood {
            case .happy: 0.9
            case .flat, .curious: 0
            case .away: 0.15
            case .looking: 0.35
            case .excited: 0
            }
        }
    }

    // MARK: - Buttons

    /// Cards: lift a touch toward you and outline in blue while pressed.
    struct CardPressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            configuration.label
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .strokeBorder(Theme.blue, lineWidth: 2)
                        .opacity(pressed ? 1 : 0)
                }
                .feelPressEffect(pressed)
                .contentShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    /// The main action: a blue capsule with white text.
    struct PrimaryButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(rounded(16))
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 13)
                .background(Theme.blue, in: Capsule())
                .brightness(configuration.isPressed ? -0.08 : 0)
                .feelPressEffect(configuration.isPressed, sinks: false)
                .contentShape(Capsule())
        }
    }

    /// A quiet outlined capsule (Add, Cancel).
    struct OutlineButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(rounded(14))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(configuration.isPressed ? Theme.faint : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.ink, lineWidth: Theme.line))
                .feelPressEffect(configuration.isPressed, sinks: false)
                .contentShape(Capsule())
        }
    }

    /// A remote-control key: white, one outline; pressed fills blue.
    struct KeyStyle: ButtonStyle {
        var tint: Color = Theme.ink

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            configuration.label
                .font(rounded(14))
                .foregroundStyle(pressed ? .white : tint)
                .frame(minWidth: 36, minHeight: 34)
                .padding(.horizontal, 6)
                .background(pressed ? Theme.blue : Theme.surface, in: shape)
                .overlay(shape.strokeBorder(pressed ? Theme.blue : Theme.ink, lineWidth: Theme.line))
                .feelPressEffect(pressed, sinks: false)
                .contentShape(shape)
        }
    }

    /// A round icon button in the header.
    struct RoundButtonStyle: ButtonStyle {
        var filled = false

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(filled ? .white : Theme.ink)
                .frame(width: 44, height: 44)
                .background(filled ? Theme.blue : (pressed ? Theme.faint : Theme.surface), in: Circle())
                .overlay(Circle().strokeBorder(filled ? Theme.blue : Theme.ink, lineWidth: Theme.line))
                .brightness(filled && pressed ? -0.08 : 0)
                .feelPressEffect(pressed, sinks: false)
                .contentShape(Circle())
        }
    }

    // MARK: - Surfaces

    struct Backdrop: View {
        var body: some View {
            Theme.background.ignoresSafeArea().accessibilityHidden(true)
        }
    }

    /// White, one outline, soft corners.
    struct Card: ViewModifier {
        var fill: Color = Theme.surface

        func body(content: Content) -> some View {
            let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            content
                .background(fill, in: shape)
                .overlay(shape.strokeBorder(Theme.ink, lineWidth: Theme.line))
        }
    }

    // MARK: - Machine card

    struct MachineTile: View {
        let machine: Machine
        let status: MachineStore.Status
        let isConnecting: Bool

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Face(mood: Mood(status, connecting: isConnecting),
                         shell: Shell(symbol: machine.symbolName), size: 64)
                    Spacer(minLength: 6)
                    Circle()
                        .fill(dot)
                        .frame(width: 8, height: 8)
                        .padding(.top, 4)
                }
                Spacer(minLength: 14)
                Text(machine.name)
                    .font(rounded(18))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(rounded(13, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .padding(.top, 2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 156, alignment: .leading)
            .modifier(Card())
            .animation(Theme.settle, value: status)
            .animation(Theme.settle, value: isConnecting)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(machine.name), \(accessibilityStatus)")
            .accessibilityHint("Connects to this computer")
        }

        private var dot: Color {
            switch status {
            case .online: Theme.blue
            case .offline: Theme.faint
            case .unknown: Theme.muted.opacity(0.4)
            }
        }

        private var subtitle: String {
            if isConnecting { return "Saying hello…" }
            switch status {
            case .online(let ms): return "Here · \(Int(ms.rounded())) ms"
            case .offline: return "Away"
            case .unknown: return "Looking…"
            }
        }

        private var accessibilityStatus: String {
            switch status {
            case .online(let ms): "online, \(Int(ms.rounded())) milliseconds"
            case .unknown: "checking"
            case .offline: "offline"
            }
        }
    }

    // MARK: - Header

    struct Header: View {
        let statuses: [UnitStatus]
        let nearbyCount: Int
        let onAdd: () -> Void
        let onSettings: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    Mascot(pose: .hello, size: 42, arrives: false)
                    Text("Shellet")
                        .font(rounded(34, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button(action: onSettings) { Image(systemName: "slider.horizontal.3") }
                        .buttonStyle(RoundButtonStyle())
                        .accessibilityLabel("Config")
                    Button(action: onAdd) { Image(systemName: "plus") }
                        .buttonStyle(RoundButtonStyle(filled: true))
                        .accessibilityLabel("Add computer")
                }
                Text(summary)
                    .font(rounded(15, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .contentTransition(.numericText())
                    .animation(Theme.settle, value: summary)
            }
            .padding(.top, 8)
        }

        /// "2 here · 1 away · 3 nearby", leaving out the zeros.
        private var summary: String {
            let here = statuses.filter { if case .online = $0.status { true } else { false } }.count
            let away = statuses.filter { $0.status == .offline }.count
            var parts: [String] = []
            if here > 0 { parts.append("\(here) here") }
            if away > 0 { parts.append("\(away) away") }
            if nearbyCount > 0 { parts.append("\(nearbyCount) nearby") }
            return parts.isEmpty ? "Say hello to your computers" : parts.joined(separator: " · ")
        }
    }

    struct SectionTitle: View {
        let text: String

        var body: some View {
            Text(text)
                .font(rounded(15, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Nearby

    struct NearbyRow: View {
        let service: BonjourBrowser.Service
        let onAdd: () -> Void

        var body: some View {
            HStack(spacing: 14) {
                Face(mood: .curious,
                     shell: Shell(symbol: Machine.symbolName(kind: service.kind, model: service.model)),
                     size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(service.name).font(rounded(16)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(subtitle).font(rounded(12, weight: .medium)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                if service.isResolved {
                    Button("Add", action: onAdd)
                        .buttonStyle(OutlineButtonStyle())
                        .accessibilityLabel("Add \(service.name)")
                } else {
                    Text("Finding…").font(rounded(12, weight: .medium)).foregroundStyle(Theme.muted)
                        .accessibilityLabel("Finding address")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }

        private var subtitle: String {
            let kind = Machine.friendlyModel(kind: service.kind, model: service.model)
            guard let host = service.host else { return kind }
            let shortHost = host.hasSuffix(".local") ? String(host.dropLast(6)) : host
            return "\(kind) · \(shortHost)"
        }
    }

    // MARK: - States

    struct ErrorBanner: View {
        let message: String
        let onDismiss: () -> Void

        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                Mascot(pose: .worried, size: 44, arrives: false)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Couldn't connect").font(rounded(16)).foregroundStyle(Theme.ink)
                    Text(message).font(rounded(14, weight: .regular)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(action: onDismiss) { Image(systemName: "xmark") }
                    .buttonStyle(KeyStyle())
                    .accessibilityLabel("Dismiss")
            }
            .padding(14)
            .modifier(Card())
        }
    }

    struct EmptyMachines: View {
        let isBrowsing: Bool
        let onAdd: () -> Void

        var body: some View {
            VStack(spacing: 16) {
                Mascot(pose: .wave, size: 150)
                Text("No one here yet")
                    .font(rounded(24, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text("Turn on Screen Sharing on a Mac and it shows up here. It's in System\u{00A0}Settings\u{00A0}›\u{00A0}General\u{00A0}›\u{00A0}Sharing.")
                    .font(rounded(15, weight: .regular))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                Button(action: onAdd) { Label("Add by address", systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
        }
    }

    // MARK: - Editor and remote

    struct EditorHero: View {
        let machine: Machine
        private var seed: String { machine.name.isEmpty ? machine.host : machine.name }

        var body: some View {
            VStack(spacing: 12) {
                Face(mood: seed.isEmpty ? .curious : .happy, shell: Shell(symbol: machine.symbolName), size: 84)
                Text(seed.isEmpty ? "New computer" : seed)
                    .font(rounded(20, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .animation(Theme.settle, value: seed)
            .accessibilityHidden(true)
        }
    }

    struct ConnectingCard: View {
        let name: String
        let onCancel: () -> Void

        var body: some View {
            VStack(spacing: 14) {
                MascotScuttle(size: 72)
                VStack(spacing: 2) {
                    Text("Saying hello to").font(rounded(14, weight: .medium)).foregroundStyle(Theme.muted)
                    Text(name).font(rounded(22, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1)
                }
                Button("Cancel", action: onCancel).buttonStyle(OutlineButtonStyle())
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
            .modifier(Card())
        }
    }

    // MARK: - Home

    struct Home: View {
        let model: HomeModel

        @State private var tilesShown = HomeReveal.played
        @Environment(\.dynamicTypeSize) private var typeSize
        @Environment(\.horizontalSizeClass) private var sizeClass
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Header(statuses: model.statuses, nearbyCount: model.nearby.count,
                           onAdd: model.addManually, onSettings: model.openSettings)

                    if let message = model.lastError {
                        ErrorBanner(message: message, onDismiss: model.dismissError)
                            .feelDragToDismiss(edge: .trailing) { model.dismissError() }
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if model.isEmpty {
                        EmptyMachines(isBrowsing: model.isBrowsing, onAdd: model.addManually)
                            .transition(.opacity)
                    } else if model.machines.isEmpty {
                        FirstComputerHint()
                            .transition(.opacity)
                    }

                    if !model.machines.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Your computers")
                            LazyVGrid(columns: homeColumns(typeSize: typeSize, sizeClass: sizeClass, spacing: 12), spacing: 12) {
                                ForEach(Array(model.machines.enumerated()), id: \.element.id) { index, machine in
                                    Button { model.open(machine) } label: {
                                        MachineTile(machine: machine, status: model.status(machine),
                                                    isConnecting: model.connectingID == machine.id)
                                    }
                                    .buttonStyle(CardPressStyle())
                                    .contextMenu { MachineMenu(machine: machine, model: model) }
                                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                                    .opacity(tilesShown || reduceMotion ? 1 : 0)
                                    .offset(y: tilesShown || reduceMotion ? 0 : 10)
                                    .animation(Theme.settle.delay(Double(min(index, 8)) * 0.04), value: tilesShown)
                                }
                            }
                        }
                    }

                    if !model.nearby.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Nearby")
                            VStack(spacing: 0) {
                                ForEach(Array(model.nearby.enumerated()), id: \.element.id) { index, service in
                                    VStack(spacing: 0) {
                                        if index > 0 { Rectangle().fill(Theme.faint).frame(height: 1).padding(.leading, 66) }
                                        NearbyRow(service: service) { model.add(service) }
                                    }
                                    .transition(.opacity)
                                }
                            }
                            .modifier(Card())
                        }
                        .transition(.opacity)
                    }

                    if let failure = model.browseFailure {
                        Label(failure, systemImage: "wifi.exclamationmark")
                            .font(rounded(13, weight: .medium))
                            .foregroundStyle(Theme.muted)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 48)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
                .animation(Theme.settle, value: model.machines.map(\.id))
                .animation(Theme.settle, value: model.nearby.map(\.id))
                .animation(Feel.toast, value: model.lastError)
            }
            .scrollIndicators(.hidden)
            .background { Backdrop() }
            .onAppear {
                tilesShown = true
                HomeReveal.played = true
            }
        }
    }
}
