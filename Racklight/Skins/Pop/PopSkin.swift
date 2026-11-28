import SwiftUI

/// The "Pop" skin: loud and friendly. Cream paper, thick black outlines, flat
/// bright colours, hard offset shadows that buttons physically press into, and
/// tilted sticker labels.
enum Pop {
    enum Theme {
        static let backgroundUIColor = UIColor(hex: 0xFFF4E0)
        static let background = Color(uiColor: backgroundUIColor)
        static let ink = Color(hex: 0x111111)
        static let paper = Color.white
        static let muted = Color(hex: 0x111111).opacity(0.62)
        static let offline = Color(hex: 0xE4DED2)

        static let tomato = Color(hex: 0xFF6B4A)
        static let sky = Color(hex: 0x5BC0EB)
        static let lemon = Color(hex: 0xFDE74C)
        static let mint = Color(hex: 0x9BE564)
        static let lilac = Color(hex: 0xC3A6FF)
        static let pink = Color(hex: 0xFF8FC7)
        static let tangerine = Color(hex: 0xFFA94D)

        static let outline: CGFloat = 2.5
        static let shadow: CGFloat = 5

        static var settle: Animation { Feel.pop }

        /// A stable colour per machine, from its name (FNV-1a with a final mix).
        static func color(for seed: String) -> Color {
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in seed.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 0x100_0000_01b3
            }
            hash ^= hash >> 33
            hash = hash &* 0xff51_afd7_ed55_8ccd
            hash ^= hash >> 33
            let colours = [sky, lemon, mint, lilac, pink, tangerine]
            return colours[Int(hash % UInt64(colours.count))]
        }
    }

    static func rounded(_ size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    // MARK: - Surfaces

    /// Cream with a scattering of small dots.
    struct Backdrop: View {
        var body: some View {
            ZStack {
                Theme.background
                Canvas { context, size in
                    let dot = Path(ellipseIn: CGRect(x: 0, y: 0, width: 2.5, height: 2.5))
                    var y: CGFloat = 12
                    var row = 0
                    while y < size.height {
                        var x: CGFloat = row % 2 == 0 ? 12 : 24
                        while x < size.width {
                            context.fill(dot.offsetBy(dx: x, dy: y), with: .color(Theme.ink.opacity(0.07)))
                            x += 24
                        }
                        y += 20
                        row += 1
                    }
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    /// Flat fill, thick black outline, hard shadow down and to the right.
    struct Chunky: ViewModifier {
        var fill: Color
        var radius: CGFloat = 18
        var shadow: CGFloat = Theme.shadow

        func body(content: Content) -> some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content
                .background(fill, in: shape)
                .overlay(shape.strokeBorder(Theme.ink, lineWidth: Theme.outline))
                .background(shape.fill(Theme.ink).offset(x: shadow, y: shadow))
        }
    }

    /// A tilted label, like a sticker slapped on.
    struct Sticker: View {
        let text: String
        var fill: Color = Theme.ink
        var textColor: Color = .white
        var tilt: Double = -5

        var body: some View {
            Text(text)
                .font(rounded(11, weight: .black))
                .textCase(.uppercase)
                .foregroundStyle(textColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(fill, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.ink, lineWidth: 2))
                .rotationEffect(.degrees(tilt))
        }
    }

    // MARK: - Buttons

    /// The press goes *into* the shadow: the face moves down-right until it sits on
    /// it, so it feels like a real button being pushed. Draws the shadow itself.
    struct ChunkyPressStyle: ButtonStyle {
        var radius: CGFloat = 18
        var depth: CGFloat = Theme.shadow

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            configuration.label
                .offset(x: pressed ? depth - 1 : 0, y: pressed ? depth - 1 : 0)
                .background(shape.fill(Theme.ink).offset(x: depth, y: depth))
                .feelPressEffect(pressed, sinks: false)
                .contentShape(shape)
        }
    }

    /// A filled pill with an outline and a hard shadow.
    struct PillButtonStyle: ButtonStyle {
        var fill: Color = Theme.lemon
        var textColor: Color = Theme.ink

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(rounded(15, weight: .heavy))
                .foregroundStyle(textColor)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(fill, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.ink, lineWidth: Theme.outline))
                .offset(x: pressed ? 3 : 0, y: pressed ? 3 : 0)
                .background(Capsule().fill(Theme.ink).offset(x: 3.5, y: 3.5))
                .feelPressEffect(pressed, sinks: false)
                .contentShape(Capsule())
        }
    }

    typealias PrimaryButtonStyle = PillButtonStyle

    /// A remote-control key.
    struct KeyStyle: ButtonStyle {
        var fill: Color = Theme.paper

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            configuration.label
                .font(rounded(14, weight: .heavy))
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 34, minHeight: 30)
                .padding(.horizontal, 6)
                .background(fill, in: shape)
                .overlay(shape.strokeBorder(Theme.ink, lineWidth: 2))
                .offset(x: pressed ? 2.5 : 0, y: pressed ? 2.5 : 0)
                .background(shape.fill(Theme.ink).offset(x: 3, y: 3))
                .feelPressEffect(pressed, sinks: false)
                .contentShape(shape)
        }
    }

    /// A round icon button in the header.
    struct RoundButtonStyle: ButtonStyle {
        var fill: Color

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(.system(size: 18, weight: .heavy))
                .foregroundStyle(Theme.ink)
                .frame(width: 46, height: 46)
                .background(fill, in: Circle())
                .overlay(Circle().strokeBorder(Theme.ink, lineWidth: Theme.outline))
                .offset(x: pressed ? 3 : 0, y: pressed ? 3 : 0)
                .background(Circle().fill(Theme.ink).offset(x: 3.5, y: 3.5))
                .feelPressEffect(pressed, sinks: false)
                .contentShape(Circle())
        }
    }

    // MARK: - Activity

    /// Three dots hopping in turn: something is happening.
    struct HoppingDots: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            TimelineView(.periodic(from: .now, by: 0.18)) { context in
                let step = Int(context.date.timeIntervalSinceReferenceDate / 0.18) % 4
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill([Theme.tomato, Theme.lemon, Theme.sky][index])
                            .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2))
                            .frame(width: 12, height: 12)
                            .offset(y: !reduceMotion && step == index ? -6 : 0)
                            .animation(Feel.pop, value: step)
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: - Machine card

    struct MachineTile: View {
        let machine: Machine
        let status: MachineStore.Status
        let isConnecting: Bool

        private var fill: Color { status == .offline ? Theme.offline : Theme.color(for: machine.name) }

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: machine.symbolName)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 46, height: 46)
                        .background(Theme.paper, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2))
                        .accessibilityHidden(true)
                    Spacer(minLength: 6)
                    if isConnecting {
                        Sticker(text: "Going!", fill: Theme.lemon, textColor: Theme.ink, tilt: 6)
                    } else {
                        sticker
                    }
                }

                Spacer(minLength: 16)

                Text(machine.name)
                    .font(rounded(19))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(subtitle)
                    .font(rounded(13, weight: .bold))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .padding(.top, 2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 162, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.ink, lineWidth: Theme.outline))
            .animation(Theme.settle, value: status)
            .animation(Theme.settle, value: isConnecting)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(machine.name), \(accessibilityStatus)")
            .accessibilityHint("Connects to this computer")
        }

        @ViewBuilder private var sticker: some View {
            switch status {
            case .online: Sticker(text: "Online")
            case .offline: Sticker(text: "Offline", fill: Theme.paper, textColor: Theme.ink, tilt: 4)
            case .unknown: Sticker(text: "Checking", fill: Theme.paper, textColor: Theme.ink, tilt: -3)
            }
        }

        private var subtitle: String {
            if case .online(let ms) = status { return "\(Int(ms.rounded())) ms away" }
            return machine.displayAddress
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
        let nearbyIDs: [String]
        let onAdd: () -> Void
        let onSettings: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    Text("Racklight")
                        .font(rounded(40, weight: .black))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button(action: onSettings) { Image(systemName: "paintpalette.fill") }
                        .buttonStyle(RoundButtonStyle(fill: Theme.paper))
                        .accessibilityLabel("Appearance")
                    Button(action: onAdd) { Image(systemName: "plus") }
                        .buttonStyle(RoundButtonStyle(fill: Theme.lemon))
                        .accessibilityLabel("Add computer")
                }

                HStack(spacing: 10) {
                    if !statuses.isEmpty {
                        Sticker(text: "\(onlineCount) up", fill: Theme.mint, textColor: Theme.ink, tilt: -4)
                    }
                    if statuses.count > onlineCount {
                        Sticker(text: "\(statuses.count - onlineCount) down", fill: Theme.paper, textColor: Theme.ink, tilt: 3)
                    }
                    if !nearbyIDs.isEmpty {
                        Sticker(text: "\(nearbyIDs.count) nearby", fill: Theme.sky, textColor: Theme.ink, tilt: -2)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        ForEach(statuses) { unit in
                            Circle()
                                .fill(dotColor(unit.status))
                                .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 1.5))
                                .frame(width: 11, height: 11)
                        }
                    }
                    .animation(Theme.settle, value: statuses)
                    .accessibilityHidden(true)
                }
            }
            .padding(.top, 8)
        }

        private var onlineCount: Int {
            statuses.filter { if case .online = $0.status { true } else { false } }.count
        }

        private func dotColor(_ status: MachineStore.Status) -> Color {
            switch status {
            case .online: Theme.mint
            case .offline: Theme.offline
            case .unknown: Theme.lemon
            }
        }
    }

    /// A section title with a highlighter stroke behind it.
    struct SectionTitle: View {
        let text: String
        var highlight: Color = Theme.lemon

        var body: some View {
            Text(text)
                .font(rounded(22, weight: .black))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 4)
                .background(alignment: .bottom) {
                    Capsule().fill(highlight).frame(height: 11).offset(y: -3)
                }
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Nearby

    struct NearbyRow: View {
        let service: BonjourBrowser.Service
        let onAdd: () -> Void

        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: Machine.symbolName(kind: service.kind, model: service.model))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 42, height: 42)
                    .background(Theme.color(for: service.name), in: Circle())
                    .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(service.name).font(rounded(16)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(subtitle).font(rounded(12, weight: .bold)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                if service.isResolved {
                    Button(action: onAdd) { Text("Add") }
                        .buttonStyle(PillButtonStyle())
                        .accessibilityLabel("Add \(service.name)")
                } else {
                    Text("Finding…").font(rounded(12, weight: .bold)).foregroundStyle(Theme.muted)
                        .accessibilityLabel("Finding address")
                }
            }
            .padding(.horizontal, 14)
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
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Couldn't connect").font(rounded(17, weight: .black)).foregroundStyle(Theme.ink)
                    Text(message).font(rounded(14, weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.8))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(action: onDismiss) { Image(systemName: "xmark") }
                    .buttonStyle(KeyStyle())
                    .accessibilityLabel("Dismiss")
            }
            .padding(14)
            .modifier(Chunky(fill: Theme.tomato))
        }
    }

    struct EmptyMachines: View {
        let isBrowsing: Bool
        let onAdd: () -> Void

        var body: some View {
            VStack(spacing: 18) {
                Image(systemName: "server.rack")
                    .font(.system(size: 50, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 130, height: 130)
                    .modifier(Chunky(fill: Theme.lemon, radius: 65, shadow: 7))
                    .rotationEffect(.degrees(-6))
                    .padding(.bottom, 4)
                    .accessibilityHidden(true)
                Text("No computers yet")
                    .font(rounded(26, weight: .black))
                    .foregroundStyle(Theme.ink)
                if isBrowsing {
                    HStack(spacing: 10) {
                        HoppingDots()
                        Text("Looking around your network").font(rounded(14, weight: .bold)).foregroundStyle(Theme.muted)
                    }
                }
                Text("Turn on Screen Sharing on a Mac and it pops up here. It's in System\u{00A0}Settings\u{00A0}›\u{00A0}General\u{00A0}›\u{00A0}Sharing.")
                    .font(rounded(15, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                Button(action: onAdd) { Label("Add by address", systemImage: "plus") }
                    .buttonStyle(PillButtonStyle())
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }

    // MARK: - Editor and remote

    struct EditorHero: View {
        let machine: Machine
        private var seed: String { machine.name.isEmpty ? machine.host : machine.name }

        var body: some View {
            VStack(spacing: 12) {
                Image(systemName: machine.symbolName)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 88, height: 88)
                    .modifier(Chunky(fill: seed.isEmpty ? Theme.lemon : Theme.color(for: seed), radius: 44))
                    .contentTransition(.symbolEffect(.replace))
                Text(seed.isEmpty ? "New computer" : seed)
                    .font(rounded(22, weight: .black))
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
                HoppingDots()
                VStack(spacing: 2) {
                    Text("Connecting to").font(rounded(14, weight: .bold)).foregroundStyle(Theme.muted)
                    Text(name).font(rounded(24, weight: .black)).foregroundStyle(Theme.ink).lineLimit(1)
                }
                Button("Cancel", action: onCancel).buttonStyle(KeyStyle())
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
            .modifier(Chunky(fill: Theme.paper, radius: 24))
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
                VStack(alignment: .leading, spacing: 30) {
                    Header(statuses: model.statuses, nearbyIDs: model.nearby.map(\.id),
                           onAdd: model.addManually, onSettings: model.openSettings)

                    if let message = model.lastError {
                        ErrorBanner(message: message, onDismiss: model.dismissError)
                            .feelDragToDismiss(edge: .trailing) { model.dismissError() }
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if model.isEmpty {
                        EmptyMachines(isBrowsing: model.isBrowsing, onAdd: model.addManually)
                            .transition(.opacity)
                    }

                    if !model.machines.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            SectionTitle(text: "Your computers")
                            LazyVGrid(columns: homeColumns(typeSize: typeSize, sizeClass: sizeClass, spacing: 16), spacing: 18) {
                                ForEach(Array(model.machines.enumerated()), id: \.element.id) { index, machine in
                                    Button { model.open(machine) } label: {
                                        MachineTile(machine: machine, status: model.status(machine),
                                                    isConnecting: model.connectingID == machine.id)
                                    }
                                    .buttonStyle(ChunkyPressStyle())
                                    .contextMenu { MachineMenu(machine: machine, model: model) }
                                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                                    .opacity(tilesShown || reduceMotion ? 1 : 0)
                                    .scaleEffect(tilesShown || reduceMotion ? 1 : 0.92)
                                    .animation(Theme.settle.delay(Double(min(index, 8)) * 0.05), value: tilesShown)
                                }
                            }
                            .padding(.trailing, Theme.shadow)
                        }
                    }

                    if !model.nearby.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            SectionTitle(text: "Nearby", highlight: Theme.sky)
                            VStack(spacing: 0) {
                                ForEach(Array(model.nearby.enumerated()), id: \.element.id) { index, service in
                                    VStack(spacing: 0) {
                                        if index > 0 { Rectangle().fill(Theme.ink).frame(height: 2) }
                                        NearbyRow(service: service) { model.add(service) }
                                    }
                                    .transition(.opacity)
                                }
                            }
                            .modifier(Chunky(fill: Theme.paper))
                            .padding(.trailing, Theme.shadow)
                        }
                        .transition(.opacity)
                    }

                    if let failure = model.browseFailure {
                        Label(failure, systemImage: "wifi.exclamationmark")
                            .font(rounded(13, weight: .bold))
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
