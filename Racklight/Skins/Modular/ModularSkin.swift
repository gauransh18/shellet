import SwiftUI

/// The "Modular" skin: every computer is a hardware module in a studio rack.
/// Brushed-aluminium faceplates with corner screws, a needle gauge for latency, a
/// link LED, and an amber LCD in the header. Physical, close-up, a bit nerdy.
enum Modular {
    enum Theme {
        static let backgroundUIColor = UIColor(hex: 0x141518)
        static let background = Color(uiColor: backgroundUIColor)
        static let rail = Color(hex: 0x24262B)
        static let railEdge = Color(hex: 0x34373D)

        static let plateLight = Color(hex: 0xDEDFE2)
        static let plateDark = Color(hex: 0xB4B7BD)
        static let plateOffLight = Color(hex: 0xB9BBBF)
        static let plateOffDark = Color(hex: 0x95989E)
        /// Silkscreened text on the faceplates.
        static let ink = Color(hex: 0x24262A)
        static let inkSoft = Color(hex: 0x5B5E64)

        static let lcd = Color(hex: 0x1C1608)
        static let amber = Color(hex: 0xFFB000)
        static let ledGreen = Color(hex: 0x3BE36A)
        static let ledRed = Color(hex: 0xFF3B30)
        static let ledOff = Color(hex: 0x3A3C40)
        static let label = Color(hex: 0x9A9DA3)

        // Motion comes from the app's one feel (Feel.swift).
        static var settle: Animation { Feel.pop }

        /// Latency on a log scale, so 5 ms and 50 ms are both readable on the dial.
        static func gaugeFraction(_ status: MachineStore.Status) -> Double? {
            guard case .online(let ms) = status else { return nil }
            return min(1, log10(1 + max(ms, 0)) / log10(301))
        }
    }

    // MARK: - Type

    /// Condensed heavy capitals, like silkscreen on a panel.
    static func silkscreen(_ size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }

    // MARK: - Backdrop

    /// The inside of a rack: dark graphite with two rails of mounting holes.
    struct Backdrop: View {
        var body: some View {
            ZStack {
                Theme.background
                Canvas { context, size in
                    for x in [CGFloat(6), size.width - 12] {
                        context.fill(Path(CGRect(x: x, y: 0, width: 6, height: size.height)), with: .color(Theme.rail))
                        var y: CGFloat = 14
                        while y < size.height {
                            context.fill(Path(roundedRect: CGRect(x: x + 1.5, y: y, width: 3, height: 5), cornerRadius: 1),
                                         with: .color(.black.opacity(0.7)))
                            y += 22
                        }
                    }
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    // MARK: - Faceplate

    /// Brushed aluminium with a screw in each corner.
    struct Faceplate<Content: View>: View {
        var lit = true
        var screws = true
        @ViewBuilder var content: Content

        var body: some View {
            content
                .background {
                    ZStack {
                        LinearGradient(colors: lit ? [Theme.plateLight, Theme.plateDark] : [Theme.plateOffLight, Theme.plateOffDark],
                                       startPoint: .top, endPoint: .bottom)
                        BrushedLines()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    // The plate casts the shadow, not the text silkscreened on it.
                    .shadow(color: .black.opacity(0.5), radius: 0, y: 2)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .black.opacity(0.35)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
                .overlay {
                    if screws { CornerScrews() }
                }
        }
    }

    /// Fine horizontal grain. Deterministic, so it doesn't shimmer between renders.
    struct BrushedLines: View {
        var body: some View {
            Canvas { context, size in
                var y: CGFloat = 0
                var seed: UInt32 = 2_166_136_261
                while y < size.height {
                    seed = seed &* 16_777_619 ^ UInt32(y)
                    let alpha = Double(seed % 7) / 140
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.6)),
                                 with: .color((seed % 2 == 0 ? Color.white : Color.black).opacity(alpha)))
                    y += 1.4
                }
            }
            .allowsHitTesting(false)
        }
    }

    struct CornerScrews: View {
        var body: some View {
            GeometryReader { proxy in
                let w = proxy.size.width, h = proxy.size.height
                ForEach(0..<4, id: \.self) { corner in
                    Screw(angle: Double(corner) * 37 + 15)
                        .position(x: corner % 2 == 0 ? 9 : w - 9, y: corner < 2 ? 9 : h - 9)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    struct Screw: View {
        var angle: Double

        var body: some View {
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0xEDEEF0), Color(hex: 0x8D9096)],
                                     center: .topLeading, startRadius: 0, endRadius: 7))
                .overlay(Circle().strokeBorder(.black.opacity(0.35), lineWidth: 0.6))
                .overlay(Rectangle().fill(.black.opacity(0.45)).frame(width: 4.5, height: 1).rotationEffect(.degrees(angle)))
                .frame(width: 7, height: 7)
        }
    }

    // MARK: - Instruments

    /// A small analogue dial. The needle rests on the left when there's no link.
    struct Gauge: View {
        let fraction: Double?
        var width: CGFloat = 64
        /// Sweeps back and forth while waiting (scanning, connecting): progress.
        var searching = false

        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var sweep = false

        private var height: CGFloat { width * 0.58 }

        var body: some View {
            let angle: Double = {
                if searching && !reduceMotion { return sweep ? 70 : -70 }
                guard let fraction else { return -88 }
                return -88 + fraction * 176
            }()
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(hex: 0xF6F2E6))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.black.opacity(0.45), lineWidth: 1))
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height - 4)
                    let radius = size.width / 2 - 7
                    for i in 0...10 {
                        let a = Double.pi - Double(i) / 10 * Double.pi
                        let long = i % 5 == 0
                        let inner = radius - (long ? 6 : 3.5)
                        var p = Path()
                        p.move(to: CGPoint(x: center.x + cos(a) * inner, y: center.y - sin(a) * inner))
                        p.addLine(to: CGPoint(x: center.x + cos(a) * radius, y: center.y - sin(a) * radius))
                        context.stroke(p, with: .color(i >= 8 ? Theme.ledRed : Theme.ink), lineWidth: long ? 1.2 : 0.8)
                    }
                }
                // The needle sits in the top half of a box twice its length, so the box's
                // centre is the pivot; the box is then lifted so the pivot is 4 pt up.
                let needle = width / 2 - 9
                VStack(spacing: 0) {
                    Capsule()
                        .fill(fraction == nil && !searching ? Theme.inkSoft : Theme.ledRed)
                        .frame(width: 1.6, height: needle)
                    Color.clear.frame(width: 1.6, height: needle)
                }
                .rotationEffect(.degrees(angle))
                .offset(y: needle - 4)
                Circle().fill(Theme.ink).frame(width: 5, height: 5).offset(y: -1.5)
            }
            .frame(width: width, height: height)
            .animation(Theme.settle, value: fraction)
            .onAppear {
                guard searching, !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { sweep = true }
            }
            .accessibilityHidden(true)
        }
    }

    /// A round indicator lamp.
    struct LED: View {
        let color: Color
        var lit = true
        var size: CGFloat = 8

        var body: some View {
            Circle()
                .fill(lit ? color : Theme.ledOff)
                .overlay(Circle().fill(.white.opacity(lit ? 0.55 : 0.15)).frame(width: size * 0.35, height: size * 0.35).offset(x: -size * 0.15, y: -size * 0.15))
                .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 0.8))
                .frame(width: size, height: size)
                .shadow(color: lit ? color.opacity(0.9) : .clear, radius: size * 0.6)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Buttons

    /// A metal push key: travels down a couple of points under the finger.
    struct KeyStyle: ButtonStyle {
        var labelColor: Color = Theme.ink
        var amberLit = false

        func makeBody(configuration: Configuration) -> some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(silkscreen(13))
                .tracking(1)
                .textCase(.uppercase)
                .foregroundStyle(labelColor)
                .frame(minWidth: 34, minHeight: 30)
                .padding(.horizontal, 8)
                .background {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(LinearGradient(colors: amberLit ? [Color(hex: 0xFFC94D), Theme.amber] : [Color(hex: 0xE4E5E8), Color(hex: 0xA9ACB2)],
                                             startPoint: .top, endPoint: .bottom))
                        .brightness(pressed ? -0.08 : 0)
                }
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.black.opacity(0.55), lineWidth: 1))
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.black).offset(y: pressed ? 0.5 : 2.5))
                .offset(y: pressed ? 2 : 0)
                .shadow(color: amberLit ? Theme.amber.opacity(pressed ? 0.3 : 0.55) : .clear, radius: 6)
                .feelPressEffect(pressed, sinks: false)
                .contentShape(Rectangle())
        }
    }

    /// Whole modules press in slightly, as if seated into the rack.
    struct ModulePressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .brightness(configuration.isPressed ? -0.05 : 0)
                .feelPressEffect(configuration.isPressed, size: .large)
        }
    }

    struct PrimaryButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            KeyStyle(labelColor: .black, amberLit: true).makeBody(configuration: configuration)
        }
    }

    // MARK: - Machine module

    struct MachineTile: View {
        let machine: Machine
        let slot: String
        let status: MachineStore.Status
        let isConnecting: Bool

        var body: some View {
            Faceplate(lit: status != .offline) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Text(slot).font(silkscreen(10, weight: .bold)).tracking(1).foregroundStyle(Theme.inkSoft)
                        Spacer(minLength: 4)
                        LED(color: ledColor, lit: status != .offline)
                        Text(isConnecting ? "Patch" : "Link").font(silkscreen(10, weight: .bold)).tracking(1)
                            .textCase(.uppercase).foregroundStyle(Theme.inkSoft)
                    }
                    .padding(.horizontal, 10)

                    HStack(alignment: .bottom, spacing: 8) {
                        Gauge(fraction: Theme.gaugeFraction(status), width: 70, searching: isConnecting)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(readout).font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.ink)
                                .contentTransition(.numericText())
                            Text("ms").font(silkscreen(9, weight: .bold)).tracking(1).foregroundStyle(Theme.inkSoft)
                        }
                    }
                    .padding(.top, 10)

                    Spacer(minLength: 10)

                    Text(machine.name)
                        .font(silkscreen(17))
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 5) {
                        Image(systemName: machine.symbolName).font(.system(size: 10, weight: .semibold))
                        Text(machine.displayAddress).lineLimit(1).truncationMode(.middle)
                    }
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.inkSoft)
                    .padding(.top, 3)
                }
                .padding(.horizontal, 12)
                .padding(.top, 20)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, minHeight: 176, alignment: .leading)
            }
            .animation(Theme.settle, value: status)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(machine.name), \(accessibilityStatus)")
            .accessibilityHint("Connects to this computer")
        }

        private var ledColor: Color {
            switch status {
            case .online: Theme.ledGreen
            case .unknown: Theme.amber
            case .offline: Theme.ledRed
            }
        }

        private var readout: String {
            if case .online(let ms) = status { return String(format: "%03d", min(Int(ms.rounded()), 999)) }
            return "---"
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
            Faceplate {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 10) {
                        Mascot(pose: .hello, size: 44, arrives: false)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Shellet").font(silkscreen(30, weight: .black)).textCase(.uppercase)
                                .foregroundStyle(Theme.ink)
                                .accessibilityAddTraits(.isHeader)
                            Text("Remote module system · Mk I").font(silkscreen(10, weight: .bold)).tracking(1.2)
                                .textCase(.uppercase).foregroundStyle(Theme.inkSoft)
                        }
                        Spacer(minLength: 8)
                        Button(action: onSettings) { Image(systemName: "slider.vertical.3") }
                            .buttonStyle(KeyStyle())
                            .accessibilityLabel("Config")
                        Button(action: onAdd) { Image(systemName: "plus") }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityLabel("Add computer")
                    }

                    HStack(spacing: 10) {
                        LCD(text: String(format: "%02d/%02d", onlineCount, statuses.count), caption: "Online")
                        LCD(text: String(format: "%02d", nearbyIDs.count), caption: "Near")
                        HStack(spacing: 5) {
                            ForEach(statuses) { unit in
                                switch unit.status {
                                case .online: LED(color: Theme.ledGreen)
                                case .unknown: LED(color: Theme.amber)
                                case .offline: LED(color: Theme.ledRed, lit: false)
                                }
                            }
                            ForEach(nearbyIDs, id: \.self) { _ in
                                Circle().strokeBorder(Theme.inkSoft, lineWidth: 1).frame(width: 8, height: 8)
                            }
                        }
                        .animation(Theme.settle, value: statuses)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 20)
            }
        }

        private var onlineCount: Int {
            statuses.filter { if case .online = $0.status { true } else { false } }.count
        }
    }

    /// An amber backlit LCD window.
    struct LCD: View {
        let text: String
        let caption: String

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text(text)
                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.amber)
                    .shadow(color: Theme.amber.opacity(0.7), radius: 4)
                    .contentTransition(.numericText())
                Text(caption).font(silkscreen(8, weight: .bold)).tracking(1).textCase(.uppercase)
                    .foregroundStyle(Theme.amber.opacity(0.6))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.lcd, in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.6), lineWidth: 1.5))
            .accessibilityElement(children: .combine)
        }
    }

    /// A row label stencilled on the rack between groups of modules.
    struct RailLabel: View {
        let text: String
        var trailing: String?

        var body: some View {
            HStack(spacing: 8) {
                Text(text).font(silkscreen(12)).tracking(2).textCase(.uppercase).foregroundStyle(Theme.label)
                Rectangle().fill(Theme.railEdge).frame(height: 1)
                if let trailing {
                    Text(trailing).font(silkscreen(11, weight: .bold)).tracking(1.5).textCase(.uppercase)
                        .foregroundStyle(Theme.label)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Patch bay (nearby)

    struct NearbyRow: View {
        let service: BonjourBrowser.Service
        let onAdd: () -> Void

        var body: some View {
            Faceplate(screws: false) {
                HStack(spacing: 12) {
                    Image(systemName: Machine.symbolName(kind: service.kind, model: service.model))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color(hex: 0x2B2D31)).padding(9).opacity(0.12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(service.name).font(silkscreen(15)).textCase(.uppercase).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(subtitle).font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.inkSoft).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if service.isResolved {
                        Button(action: onAdd) { Text("Patch") }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityLabel("Add \(service.name)")
                    } else {
                        LED(color: Theme.amber)
                        Text("Resolve").font(silkscreen(10, weight: .bold)).tracking(1).textCase(.uppercase)
                            .foregroundStyle(Theme.inkSoft)
                            .accessibilityLabel("Finding address")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }

        private var subtitle: String {
            let kind = Machine.friendlyModel(kind: service.kind, model: service.model)
            guard let host = service.host else { return "\(kind) · resolving" }
            let shortHost = host.hasSuffix(".local") ? String(host.dropLast(6)) : host
            return "\(kind) · \(shortHost)"
        }
    }

    // MARK: - States

    /// A red fault display.
    struct ErrorBanner: View {
        let message: String
        let onDismiss: () -> Void

        var body: some View {
            HStack(alignment: .top, spacing: 10) {
                Mascot(pose: .worried, size: 40, arrives: false)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fault").font(silkscreen(13)).tracking(2).textCase(.uppercase)
                        .foregroundStyle(Theme.ledRed)
                    Text(message).font(.footnote).foregroundStyle(Color(hex: 0xF3D6D3))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(action: onDismiss) { Image(systemName: "xmark") }
                    .buttonStyle(KeyStyle())
                    .accessibilityLabel("Dismiss")
            }
            .padding(12)
            .background(Color(hex: 0x2A0F0E), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.ledRed.opacity(0.5), lineWidth: 1))
        }
    }

    /// No modules yet: a blank panel with its dial sweeping while it scans.
    struct EmptyMachines: View {
        let isBrowsing: Bool
        let onAdd: () -> Void

        var body: some View {
            VStack(spacing: 18) {
                Faceplate {
                    VStack(spacing: 12) {
                        Mascot(pose: .wave, size: 120)
                        Text("Blank panel").font(silkscreen(18, weight: .black)).tracking(2).textCase(.uppercase)
                            .foregroundStyle(Theme.ink)
                        Text(isBrowsing ? "Scanning for modules" : "No modules installed")
                            .font(silkscreen(11, weight: .bold)).tracking(1.5).textCase(.uppercase)
                            .foregroundStyle(Theme.inkSoft)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                }
                Text("Turn on Screen Sharing on a Mac and it shows up here. It's in System\u{00A0}Settings\u{00A0}›\u{00A0}General\u{00A0}›\u{00A0}Sharing.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.label)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                Button(action: onAdd) { Text("Add by address") }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(.top, 8)
        }
    }

    // MARK: - Editor and remote

    struct EditorHero: View {
        let machine: Machine
        private var seed: String { machine.name.isEmpty ? machine.host : machine.name }

        var body: some View {
            VStack(spacing: 10) {
                Faceplate {
                    VStack(spacing: 6) {
                        Image(systemName: machine.symbolName)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .contentTransition(.symbolEffect(.replace))
                        LED(color: Theme.amber)
                    }
                    .frame(width: 92, height: 92)
                }
                Text(seed.isEmpty ? "New module" : seed)
                    .font(silkscreen(20))
                    .textCase(.uppercase)
                    .foregroundStyle(.white)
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
            Faceplate {
                VStack(spacing: 10) {
                    MascotScuttle(size: 72)
                    HStack(spacing: 6) {
                        LED(color: Theme.amber)
                        Text("Patching").font(silkscreen(11, weight: .bold)).tracking(1.5).textCase(.uppercase)
                            .foregroundStyle(Theme.inkSoft)
                    }
                    Text(name).font(silkscreen(22)).textCase(.uppercase).foregroundStyle(Theme.ink).lineLimit(1)
                    Button("Cancel", action: onCancel).buttonStyle(KeyStyle())
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
            }
            .frame(width: 260)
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
                VStack(alignment: .leading, spacing: 24) {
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
                    } else if model.machines.isEmpty {
                        FirstComputerHint()
                            .transition(.opacity)
                    }

                    if !model.machines.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            RailLabel(text: "Modules", trailing: String(format: "%02d", model.machines.count))
                            LazyVGrid(columns: homeColumns(typeSize: typeSize, sizeClass: sizeClass, spacing: 10), spacing: 10) {
                                ForEach(Array(model.machines.enumerated()), id: \.element.id) { index, machine in
                                    Button { model.open(machine) } label: {
                                        MachineTile(machine: machine, slot: String(format: "Slot %02d", index + 1),
                                                    status: model.status(machine),
                                                    isConnecting: model.connectingID == machine.id)
                                    }
                                    .buttonStyle(ModulePressStyle())
                                    .hoverEffect(.lift)
                                    .contextMenu { MachineMenu(machine: machine, model: model) }
                                    .transition(.opacity)
                                    .opacity(tilesShown || reduceMotion ? 1 : 0)
                                    .offset(y: tilesShown || reduceMotion ? 0 : 10)
                                    .animation(Theme.settle.delay(Double(min(index, 8)) * 0.05), value: tilesShown)
                                }
                            }
                        }
                    }

                    if !model.nearby.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            RailLabel(text: "Patch bay", trailing: model.isBrowsing ? "Scan" : nil)
                            VStack(spacing: 8) {
                                ForEach(model.nearby) { service in
                                    NearbyRow(service: service) { model.add(service) }
                                        .transition(.opacity)
                                }
                            }
                        }
                        .transition(.opacity)
                    }

                    if let failure = model.browseFailure {
                        Label(failure, systemImage: "wifi.exclamationmark")
                            .font(.footnote)
                            .foregroundStyle(Theme.amber)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .padding(.bottom, 40)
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
