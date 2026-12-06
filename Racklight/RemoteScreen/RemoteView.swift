import RoyalVNCKit
import SwiftUI

/// The three things you do with a connected computer, side by side. Swipe between
/// them (from a screen edge, on the page switcher, or anywhere on the Dashboard), or
/// tap the switcher. The page you leave on is where the next session opens.
enum SessionPage: String, CaseIterable, Identifiable {
    // Raw value "controls" kept so a saved choice still loads.
    case dashboard = "controls", trackpad, screen

    var id: String { rawValue }
    var index: Int { Self.allCases.firstIndex(of: self)! }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .trackpad: "Trackpad"
        case .screen: "Screen"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.67percent"
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .screen: "display"
        }
    }
}

/// A live session: Dashboard | Trackpad | Screen.
/// Keeps a sideways drag on a Dashboard slider from also swiping to the next page.
/// Sliders record where they are on screen (`blocksPageSwipe()`), so a drag that
/// starts on one is never a page swipe, whatever order the gestures start in.
@Observable
final class PageSwipeLock {
    /// A slider is being dragged.
    var isHeld = false
    /// Each slider's frame in global coordinates. Not observed: it changes while
    /// scrolling, and nothing draws from it.
    @ObservationIgnored var sliderFrames: [UUID: CGRect] = [:]

    func isOnSlider(_ point: CGPoint) -> Bool {
        // A little extra height: a thumb lands a few points off the track.
        sliderFrames.values.contains { $0.insetBy(dx: -6, dy: -14).contains(point) }
    }
}

private struct BlocksPageSwipe: ViewModifier {
    @Environment(\.pageSwipeLock) private var lock
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                lock?.sliderFrames[id] = frame
            }
            .onDisappear { lock?.sliderFrames[id] = nil }
    }
}

extension View {
    /// For sliders on the Dashboard: dragging them never swipes the page.
    func blocksPageSwipe() -> some View { modifier(BlocksPageSwipe()) }
}

extension EnvironmentValues {
    /// Set by `RemoteView` for the Dashboard; nil elsewhere (sheets, Config).
    @Entry var pageSwipeLock: PageSwipeLock? = nil
}

struct RemoteView: View {
    let session: VNCSession
    let store: MachineStore

    @Environment(\.skin) private var skin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Preferences.page) private var page: SessionPage = .trackpad
    @AppStorage(Preferences.screenInput) private var screenInput: InputMode = .touch
    @AppStorage(Preferences.padShowsScreen) private var padShowsScreen = false
    @AppStorage(Preferences.showsModifiers) private var showsModifiers = false
    @State private var keyboardVisible = false
    @State private var dictation = Dictation()
    /// The dictation card is up (listening or not).
    @State private var dictating = false
    @State private var showStats = false
    /// The screen fills the whole phone: no switcher, no keys.
    @State private var fullScreen = false
    /// Finger offset while swiping between pages.
    @State private var drag: CGFloat = 0
    @State private var swipeLock = PageSwipeLock()
    /// This drag began on a slider: it adjusts the slider, not the page.
    @State private var swipeBlocked = false

    /// The saved machine this session is for (nil for a DEBUG launch-argument session).
    private var machine: Machine? {
        session.machineID.flatMap { id in store.machines.first { $0.id == id } }
    }

    private var pageInset: CGFloat { 58 }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .top) {
                HStack(spacing: 0) {
                    SessionControlsPage(session: session, store: store, machine: machine,
                                        topInset: pageInset, isActive: page == .dashboard,
                                        onSwipe: swipeGesture(width: width, fromDashboard: true))
                        .environment(\.pageSwipeLock, swipeLock)
                        .frame(width: width)
                    trackpadPage
                        .frame(width: width)
                    screenPage
                        .frame(width: width)
                        // The screen fills the safe areas above and below, but must
                        // never spill sideways onto the Trackpad page next to it.
                        .mask { Rectangle().ignoresSafeArea(edges: .vertical) }
                }
                .frame(width: width, alignment: .leading)
                .offset(x: -CGFloat(page.index) * width + banded(drag, width: width))
                .clipped()

                if !fullScreen {
                    // Swipe from either edge to change page, without stealing touches
                    // from the trackpad or the screen in between.
                    HStack {
                        edgeStrip(width: width)
                        Spacer()
                        edgeStrip(width: width)
                    }
                    .ignoresSafeArea(edges: .bottom)

                    PageSwitcher(page: Binding(get: { page }, set: { go(to: $0) }))
                        .highPriorityGesture(swipeGesture(width: width))
                        .padding(.top, 4)
                        // Scrolling content fades out under the switcher instead of
                        // showing through it.
                        .background(alignment: .top) {
                            LinearGradient(stops: [.init(color: skin.background, location: 0),
                                                   .init(color: skin.background, location: 0.7),
                                                   .init(color: skin.background.opacity(0), location: 1)],
                                           startPoint: .top, endPoint: .bottom)
                                .frame(height: pageInset + 16)
                                .padding(.top, -60)
                                .opacity(page == .dashboard ? 1 : 0)
                                .allowsHitTesting(false)
                        }
                        .transition(.move(edge: .top).combined(with: .opacity))
                } else {
                    FullScreenControls(session: session) { fullScreen = false }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                        .transition(.opacity)
                }

                // Also while paused: coming back from the background, it's reconnecting.
                if session.phase == .connecting || session.phase == .paused {
                    skin.connectingCard(name: session.machineName) { session.disconnect() }
                        .frame(maxHeight: .infinity)
                        .zIndex(2)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
        }
        .background(skin.background.ignoresSafeArea())
        .animation(reduceMotion ? Feel.reduced : Feel.panel, value: fullScreen)
        .overlay(alignment: .bottomLeading) {
            if showStats && !fullScreen && page == .screen {
                StatsOverlay(stats: session.stats,
                             framebufferSize: session.framebufferSize,
                             renderPath: session.renderPath)
                    .padding(12)
                    .padding(.bottom, 60)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if dictating && page != .dashboard {
                DictationPanel(dictation: dictation,
                               onSend: { sendDictation(pressReturn: $0) },
                               onClose: closeDictation)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? Feel.reduced : Feel.panel, value: dictating)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onChange(of: fullScreen) { _, _ in Haptics.open() }
        .onChange(of: page) { _, now in
            // The Dashboard has nothing to type into: stop listening, keep the words.
            if now == .dashboard && dictating {
                dictation.stop()
                dictating = false
            }
        }
        .onChange(of: showsModifiers) { _, shown in
            if !shown { session.releaseModifiers() }
        }
        .onAppear { Haptics.prepare() }
        .onDisappear {
            dictation.clear()
            session.releaseModifiers()
        }
    }

    // MARK: Pages

    private var trackpadPage: some View {
        TrackpadSurface(session: session, showsScreen: $padShowsScreen, keyboardVisible: $keyboardVisible,
                        showsModifiers: $showsModifiers,
                        dictating: dictating, onDictate: toggleDictation)
            .padding(.top, pageInset)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
    }

    private var screenPage: some View {
        ZStack(alignment: .bottom) {
            RemoteScreenRepresentable(session: session,
                                      framebufferSize: session.framebufferSize,
                                      cursor: session.cursorImage,
                                      hotspot: session.cursorHotspot,
                                      pointer: session.pointer,
                                      mode: screenInput,
                                      keyboardVisible: keyboardVisible,
                                      focusRect: session.focusRect,
                                      focusStretch: session.focusStretch,
                                      typingFocus: session.typingFocus)
                .ignoresSafeArea()

            if !fullScreen {
                screenKeys
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var screenKeys: some View {
        VStack(spacing: 8) {
            if showsModifiers {
                ModifierRow(session: session)
                    .transition(.opacity)
            }
            screenKeyBar
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background { skin.controlBarBackground }
        .animation(reduceMotion ? Feel.reduced : Feel.panel, value: showsModifiers)
    }

    /// The full row of keys where it fits; on a narrow phone (or with the display
    /// key too) "Control with" and Full screen move into the More menu, so the bar
    /// never grows wider than the page.
    private var screenKeyBar: some View {
        ViewThatFits(in: .horizontal) {
            keyBar(showsMode: true, showsFullScreen: true)
            keyBar(showsMode: true, showsFullScreen: false)
            keyBar(showsMode: false, showsFullScreen: false)
        }
        .buttonStyle(SkinKeyStyle(skin: skin))
    }

    private func keyBar(showsMode: Bool, showsFullScreen: Bool) -> some View {
        HStack(spacing: 6) {
            if showsMode {
                Menu {
                    inputModePicker
                } label: {
                    Image(systemName: screenInput.symbol)
                }
                .accessibilityLabel("Control with")
                .accessibilityValue(screenInput.menuTitle)
            }

            if session.displays.count > 1 {
                DisplayMenu(session: session)
            }

            Spacer(minLength: 0)

            Button("esc") {
                Haptics.key()
                session.press([.escape])
            }

            ModifierToggle(isOn: $showsModifiers)

            Button {
                Haptics.choice()
                keyboardVisible.toggle()
            } label: {
                Image(systemName: keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
            }
            .accessibilityLabel(keyboardVisible ? "Hide keyboard" : "Show keyboard")

            DictateButton(dictating: dictating, action: toggleDictation)

            if showsFullScreen {
                Button(action: enterFullScreen) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .accessibilityLabel("Full screen")
            }

            Menu {
                if !showsMode { inputModePicker }
                if !showsFullScreen {
                    Button("Full screen", systemImage: "arrow.up.left.and.arrow.down.right", action: enterFullScreen)
                }
                if !showsMode || !showsFullScreen { Divider() }
                Button("Send Tab", systemImage: "arrow.right.to.line") {
                    Haptics.key()
                    session.press([.tab])
                }
                Toggle("Show stats", isOn: $showStats)
                Picker("Render path", selection: Binding(get: { session.renderPath },
                                                         set: { session.renderPath = $0 })) {
                    ForEach(FrameRenderer.Path.allCases) { Text($0.label).tag($0) }
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("More")
        }
    }

    private var inputModePicker: some View {
        Picker("Control with", selection: Binding(get: { screenInput }, set: { new in
            guard new != screenInput else { return }
            Haptics.choice()
            screenInput = new
        })) {
            Label("Touch the screen", systemImage: InputMode.touch.symbol).tag(InputMode.touch)
            Label("Trackpad on the screen", systemImage: InputMode.trackpad.symbol).tag(InputMode.trackpad)
        }
    }

    private func enterFullScreen() {
        fullScreen = true
        keyboardVisible = false
    }

    // MARK: Dictation

    private func toggleDictation() {
        Haptics.choice()
        if dictating {
            closeDictation()
        } else {
            keyboardVisible = false
            dictating = true
            Task { await dictation.start() }
        }
    }

    private func closeDictation() {
        dictation.clear()
        dictating = false
    }

    private func sendDictation(pressReturn: Bool) {
        let text = Dictation.typeable(dictation.text)
        guard !text.isEmpty else { return }
        Haptics.key()
        session.type(text)
        if pressReturn { session.press([.return]) }
        closeDictation()
    }

    // MARK: Paging

    private func go(to target: SessionPage) {
        guard target != page else { return }
        Haptics.choice()
        if target == .dashboard { keyboardVisible = false }
        withAnimation(reduceMotion ? Feel.reduced : Feel.panel) {
            page = target
            drag = 0
        }
    }

    /// Follows the finger 1:1, then settles with the flick's speed deciding the page.
    func swipeGesture(width: CGFloat, fromDashboard: Bool = false) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                if swipeLock.isHeld || (fromDashboard && swipeLock.isOnSlider(value.startLocation)) {
                    swipeBlocked = true
                }
                guard !swipeBlocked else {
                    if drag != 0 { withAnimation(Feel.exit) { drag = 0 } }
                    return
                }
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { drag = value.translation.width }
            }
            .onEnded { value in
                guard !swipeBlocked && !swipeLock.isHeld else {
                    swipeBlocked = false
                    if drag != 0 { withAnimation(Feel.exit) { drag = 0 } }
                    return
                }
                let projected = value.predictedEndTranslation.width
                var index = page.index
                if projected < -width * 0.35 { index += 1 }
                if projected > width * 0.35 { index -= 1 }
                index = min(max(index, 0), SessionPage.allCases.count - 1)
                let target = SessionPage.allCases[index]
                if target != page { Haptics.choice() }
                if target == .dashboard { keyboardVisible = false }
                withAnimation(reduceMotion ? Feel.reduced : .interpolatingSpring(duration: 0.32, bounce: 0)) {
                    page = target
                    drag = 0
                }
            }
    }

    /// Past the first or last page the drag resists, like iOS.
    private func banded(_ x: CGFloat, width: CGFloat) -> CGFloat {
        let atStart = page.index == 0 && x > 0
        let atEnd = page.index == SessionPage.allCases.count - 1 && x < 0
        guard atStart || atEnd else { return x }
        return x / (1 + abs(x) / (width * 0.4)) * 0.6
    }

    private func edgeStrip(width: CGFloat) -> some View {
        Color.clear
            .frame(width: 22)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(swipeGesture(width: width))
            .accessibilityHidden(true)
    }
}

/// Dashboard · Trackpad · Screen, with the current page highlighted. Tap or swipe.
private struct PageSwitcher: View {
    @Binding var page: SessionPage

    @Environment(\.skin) private var skin
    @Namespace private var highlight

    /// Outer radius; the highlight inside is concentric (4 pt less), so the two
    /// shapes always match: pills in rounded skins, squares in Console.
    private var outerRadius: CGFloat { skin.palette.radius == 0 ? 0 : 23 }

    var body: some View {
        let p = skin.palette
        let inner = RoundedRectangle(cornerRadius: max(outerRadius - 4, 0), style: .continuous)
        let outer = RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
        HStack(spacing: 2) {
            ForEach(SessionPage.allCases) { option in
                Button {
                    page = option
                } label: {
                    Label(option.title, systemImage: option.symbol)
                        .labelStyle(.titleAndIcon)
                        .font(p.labelFont)
                        .textCase(p.uppercaseLabels ? .uppercase : nil)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(option == page ? p.onAccent : p.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background {
                            if option == page {
                                inner.fill(p.accent).matchedGeometryEffect(id: "page", in: highlight)
                            }
                        }
                        .contentShape(inner)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == page ? .isSelected : [])
            }
        }
        .padding(4)
        .background {
            outer.fill(p.surface.opacity(0.96))
                .overlay(outer.strokeBorder(p.stroke, lineWidth: p.strokeWidth))
                .background { if p.hardShadow { outer.fill(p.stroke).offset(x: 4, y: 4) } }
        }
        .padding(.horizontal, 12)
        .animation(Feel.pop, value: page)
    }
}

/// The Dashboard: how the Mac and the connection are doing, quick keys, the Remote
/// Login controls (power, volume, battery, Bluetooth, App Shelf) and every option
/// for the trackpad and screen, using the account you just signed in with.
private struct SessionControlsPage<Swipe: Gesture>: View {
    let session: VNCSession
    let store: MachineStore
    let machine: Machine?
    let topInset: CGFloat
    let isActive: Bool
    let onSwipe: Swipe

    @Environment(\.skin) private var skin
    @State private var controls: MacControls?
    @State private var showingShelfEditor = false
    @State private var toast: FeelToastMessage?
    @State private var layout = DashboardLayout.standard
    @State private var arranging = false
    @State private var proRequest: ProRequest?
    @Environment(ProStore.self) private var pro
    @State private var showingTerminal = false

    private var isMac: Bool { machine?.kind == .mac }

    var body: some View {
        let p = skin.palette
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(p)

                Button {
                    Haptics.warning()
                    session.disconnect()
                } label: {
                    Label("Disconnect", systemImage: "power")
                        .labelStyle(WideLabel())
                }
                .buttonStyle(PaletteTileButtonStyle(palette: p, tint: p.danger))

                if let machine {
                    Button {
                        Haptics.open()
                        showingTerminal = true
                    } label: {
                        Label("Terminal", systemImage: "apple.terminal")
                            .labelStyle(WideLabel())
                    }
                    .buttonStyle(PaletteTileButtonStyle(palette: p))
                    .accessibilityHint("Opens a terminal on \(machine.name) over SSH")
                    .fullScreenCover(isPresented: $showingTerminal) {
                        // The same account and address the screen came in on.
                        let creds = session.controlCredentials
                        var signedIn = machine
                        if let user = creds?.username, !user.isEmpty { signedIn.username = user }
                        return TerminalScreen(machine: signedIn, host: creds?.host ?? machine.host,
                                              password: creds?.password) { name in
                            var updated = machine
                            updated.username = name
                            store.save(updated, password: nil, rememberPassword: true)
                        }
                    }
                }

                // The sections, in this computer's saved order.
                // The Mac's own controls are part of Shellet Pro.
                let shown = layout.visible(isMac: isMac)
                let visible = pro.isPro ? shown : shown.filter { !$0.isMacOnly }
                let firstMacPart = visible.first(where: MacControlsSection.parts.contains)
                ForEach(visible) { section in
                    sectionView(section, palette: p, showsStatus: section == firstMacPart)
                        .transition(.opacity)
                }

                if isMac, !pro.isPro {
                    ProLockCard(feature: .dashboard, palette: p) {
                        Haptics.open()
                        proRequest = ProRequest(feature: .dashboard, machine: machine, online: true)
                    }
                }

                if let machine, !isMac {
                    Label("Power, volume, battery and app controls work with Macs. This is a \(machine.kind.label) machine.",
                          systemImage: "info.circle")
                        .font(.subheadline)
                        .foregroundStyle(p.secondary)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .paletteCard(p)
                }

                Button {
                    Haptics.open()
                    arranging = true
                } label: {
                    Label("Arrange Dashboard", systemImage: "arrow.up.arrow.down")
                        .labelStyle(WideLabel())
                }
                .buttonStyle(PaletteTileButtonStyle(palette: p))
                .accessibilityHint("Reorder or hide sections for this computer")
            }
            .animation(Feel.panel, value: layout)
            .padding(.horizontal, 16)
            .padding(.top, topInset)
            .padding(.bottom, 32)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .simultaneousGesture(onSwipe)
        .refreshable {
            await controls?.refresh()
            await controls?.refreshStats()
        }
        .sheet(isPresented: $showingShelfEditor) {
            if let controls {
                ShelfEditor(controls: controls)
                    .preferredColorScheme(skin.colorScheme)
                    .presentationCornerRadius(skin.sheetCornerRadius)
            }
        }
        .proPaywall($proRequest)
        .sheet(isPresented: $arranging) {
            ArrangeDashboard(layout: $layout, isMac: isMac, machineName: session.machineName)
                .preferredColorScheme(skin.colorScheme)
                .tint(skin.tint)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(skin.sheetCornerRadius)
        }
        .onAppear { layout = DashboardLayoutStore.load(machine?.id) }
        .onChange(of: layout) { _, new in DashboardLayoutStore.save(new, for: machine?.id) }
        .feelToast($toast)
        .onChange(of: controls?.notice) { _, notice in
            guard let notice else { return }
            toast = FeelToastMessage(notice.text, kind: notice.isError ? .error : .success)
            controls?.clearNotice()
        }
        .task(id: pro.isPro) {
            // Connect Remote Login once, in the background, with the session's account.
            // The Mac's controls are part of Shellet Pro: no connection without it.
            guard pro.isPro, controls == nil, var machine, machine.kind == .mac else { return }
            // Same address the screen came in on, so controls work over Tailscale too.
            if let host = session.controlCredentials?.host { machine.host = host }
            let made = MacControls(machine: machine)
            controls = made
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "rlMockMac") {
                await made.connect(password: "")
                return
            }
            #endif
            if let creds = session.controlCredentials {
                await made.connect(password: creds.password, username: creds.username)
            }
        }
        // Live stats only while the Dashboard is on screen.
        .task(id: isActive && controls?.phase == .ready) {
            guard isActive, let controls, controls.phase == .ready else { return }
            while !Task.isCancelled {
                await controls.refreshStats()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .onDisappear { controls?.disconnect() }
    }

    @ViewBuilder
    private func sectionView(_ section: DashboardSection, palette p: SkinPalette, showsStatus: Bool) -> some View {
        switch section {
        case .macStats:
            if let controls, controls.phase == .ready { MacStatsCard(stats: controls.stats, palette: p) }
        case .connection:
            SessionStatsCard(session: session, palette: p)
        case .quickKeys:
            QuickKeys(session: session, palette: p)
        case .keepAwake:
            if let controls, controls.phase == .ready { KeepAwakeRow(controls: controls, palette: p) }
        case .options:
            SessionOptions(session: session, palette: p)
        case .power, .sound, .brightness, .battery, .bluetooth, .appShelf:
            if let machine, let controls {
                MacControlsSection(controls: controls, palette: p,
                                   showingShelfEditor: $showingShelfEditor,
                                   onUsername: { name in
                                       var updated = machine
                                       updated.username = name
                                       store.save(updated, password: nil, rememberPassword: true)
                                   },
                                   parts: [section],
                                   showsStatus: showsStatus)
            }
        }
    }

    private func header(_ p: SkinPalette) -> some View {
        HStack(spacing: 14) {
            MachineBadge(symbol: machine?.symbolName ?? "display", size: 52)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(session.machineName)
                    .font(p.titleFont)
                    .textCase(p.uppercaseLabels ? .uppercase : nil)
                    .foregroundStyle(p.text)
                    .lineLimit(2)
                Text(subtitle)
                    .font(p.monoFont)
                    .foregroundStyle(p.secondary)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts = [session.phase == .connected ? "Connected" : "Connecting"]
        if let model = controls?.stats.model, let machine {
            parts.append(Machine.friendlyModel(kind: machine.kind, model: model))
        }
        if let version = controls?.system.macOSVersion { parts.append("macOS \(version)") }
        if let uptime = controls?.system.uptime { parts.append("up \(uptime)") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Arrange

/// Reorder and hide the Dashboard's sections, saved for this computer.
private struct ArrangeDashboard: View {
    @Binding var layout: DashboardLayout
    let isMac: Bool
    let machineName: String

    @Environment(\.dismiss) private var dismiss

    /// Sections that apply to this computer, in the saved order.
    private var rows: [DashboardSection] {
        layout.order.filter { isMac || !$0.isMacOnly }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(rows) { section in
                        Toggle(isOn: Binding(get: { !layout.hidden.contains(section) }, set: { shown in
                            Haptics.choice()
                            if shown { layout.hidden.remove(section) } else { layout.hidden.insert(section) }
                        })) {
                            Label(section.title, systemImage: section.symbol)
                                .foregroundStyle(layout.hidden.contains(section) ? .secondary : .primary)
                        }
                    }
                    .onMove(perform: move)
                } footer: {
                    Text("Drag to reorder; switch off what you don't use. Saved for \(machineName) on this iPhone.")
                }

                Section {
                    Button("Reset to default", role: .destructive) {
                        Haptics.choice()
                        layout = .standard
                    }
                    .disabled(layout == .standard)
                }
            }
            // Always in edit mode, so the drag handles are there straight away.
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Arrange Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// Moves within the rows shown here, keeping sections that don't apply to this
    /// computer where they were in the full order.
    private func move(from source: IndexSet, to destination: Int) {
        var shown = rows
        shown.move(fromOffsets: source, toOffset: destination)
        var iterator = shown.makeIterator()
        layout.order = layout.order.map { section in
            (isMac || !section.isMacOnly) ? (iterator.next() ?? section) : section
        }
        Haptics.choice()
    }
}

// MARK: - Dashboard cards

private struct DashboardTitle: View {
    let text: String
    let palette: SkinPalette

    var body: some View {
        Text(text)
            .font(palette.labelFont)
            .textCase(palette.uppercaseLabels ? .uppercase : nil)
            .foregroundStyle(palette.text)
            .accessibilityAddTraits(.isHeader)
    }
}

/// CPU, memory, disk and load, as four small meters.
private struct MacStatsCard: View {
    let stats: MacStats
    let palette: SkinPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashboardTitle(text: "This Mac", palette: palette)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                meter("CPU", value: stats.cpuPercent.map { "\(Int($0.rounded()))%" },
                      fraction: stats.cpuPercent.map { $0 / 100 }, symbol: "cpu")
                meter("Memory", value: pair(stats.memoryUsedGB, stats.memoryTotalGB, unit: "GB"),
                      fraction: stats.memoryFraction, symbol: "memorychip")
                meter("Disk", value: pair(stats.diskUsedGB, stats.diskTotalGB, unit: "GB"),
                      fraction: stats.diskFraction, symbol: "internaldrive")
                meter("Load", value: stats.load.map { String(format: "%.2f", $0) },
                      fraction: nil, symbol: "chart.line.uptrend.xyaxis")
            }
        }
    }

    private func pair(_ used: Double?, _ total: Double?, unit: String) -> String? {
        guard let used, let total else { return nil }
        return "\(Int(used.rounded())) / \(Int(total.rounded())) \(unit)"
    }

    private func meter(_ title: String, value: String?, fraction: Double?, symbol: String) -> some View {
        let p = palette
        return VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(p.secondary)
            Text(value ?? "–")
                .font(p.monoFont.weight(.semibold))
                .foregroundStyle(p.text)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.stroke.opacity(0.35))
                    Capsule()
                        .fill((fraction ?? 0) > 0.85 ? p.danger : p.accent)
                        .frame(width: proxy.size.width * CGFloat(fraction ?? 0))
                }
            }
            .frame(height: 6)
            .opacity(fraction == nil ? 0 : 1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paletteCard(p)
        .animation(Feel.swap, value: fraction)
        .accessibilityElement(children: .combine)
    }
}

/// How the connection is doing: displays, frame rate, latency, how it signed in.
private struct SessionStatsCard: View {
    let session: VNCSession
    let palette: SkinPalette

    var body: some View {
        let p = palette
        let stats = session.stats
        VStack(alignment: .leading, spacing: 10) {
            DashboardTitle(text: "Connection", palette: p)
            VStack(spacing: 0) {
                row("Displays", session.displays.count > 1
                    ? "\(session.displays.count) · \(session.selectedDisplay.map { "showing \($0 + 1)" } ?? "showing all")"
                    : "1")
                row("Picture", "\(Int(session.framebufferSize.width))×\(Int(session.framebufferSize.height))")
                row("Frame rate", "\(stats.framesPerSecond) fps")
                // Only meaningful right after you've done something; a stale reading
                // (no input for a while) would read as seconds.
                row("Response", stats.inputLatencyAvgMs.flatMap { $0 < 1500 ? "\(Int($0.rounded())) ms" : nil } ?? "–")
                row("Connected in", stats.connectMs.map { "\(Int($0.rounded())) ms" } ?? "–")
                row("Sign-in", stats.authType, last: true)
            }
            .paletteCard(p)
        }
    }

    private func row(_ label: String, _ value: String, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(label).font(.subheadline).foregroundStyle(palette.secondary)
                Spacer()
                Text(value).font(palette.monoFont).foregroundStyle(palette.text)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            if !last { Rectangle().fill(palette.stroke.opacity(0.5)).frame(height: 1).padding(.leading, 14) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Mac shortcuts you'd otherwise need a keyboard for.
private struct QuickKeys: View {
    let session: VNCSession
    let palette: SkinPalette

    private struct Shortcut: Identifiable {
        let title: String
        let symbol: String
        let keys: [VNCKeyCode]
        var id: String { title }
    }

    private var shortcuts: [Shortcut] {
        [
            Shortcut(title: "Lock screen", symbol: "lock", keys: [.control, .command] + VNCKeyCode.keyCodesFrom(characters: "q")),
            Shortcut(title: "Spotlight", symbol: "magnifyingglass", keys: [.command] + VNCKeyCode.keyCodesFrom(characters: " ")),
            Shortcut(title: "Switch app", symbol: "square.stack", keys: [.command, .tab]),
            Shortcut(title: "Screenshot", symbol: "camera.viewfinder", keys: [.shift, .command] + VNCKeyCode.keyCodesFrom(characters: "4")),
            Shortcut(title: "Force Quit", symbol: "xmark.octagon", keys: [.option, .command, .escape]),
            Shortcut(title: "Close window", symbol: "xmark.square", keys: [.command] + VNCKeyCode.keyCodesFrom(characters: "w")),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DashboardTitle(text: "Quick keys", palette: palette)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                ForEach(shortcuts) { shortcut in
                    Button {
                        Haptics.key()
                        session.press(shortcut.keys)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: shortcut.symbol).font(.system(size: 18, weight: .semibold))
                            Text(shortcut.title).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(PaletteTileButtonStyle(palette: palette))
                }
            }
        }
    }
}

private struct KeepAwakeRow: View {
    let controls: MacControls
    let palette: SkinPalette

    var body: some View {
        Toggle(isOn: Binding(get: { controls.keptAwake }, set: { on in
            Haptics.choice()
            Task { await controls.setKeepAwake(on) }
        })) {
            Label("Keep display awake for 1 hour", systemImage: "cup.and.saucer")
                .font(.subheadline)
                .foregroundStyle(palette.text)
        }
        .tint(palette.accent)
        .padding(14)
        .paletteCard(palette)
    }
}

/// Every option for the trackpad and the screen, so they can be changed without
/// leaving the session. The same settings as Config on the home screen.
private struct SessionOptions: View {
    let session: VNCSession
    let palette: SkinPalette

    @AppStorage(Preferences.screenInput) private var screenInput: InputMode = .touch
    @AppStorage(Preferences.pointerSpeed) private var pointerSpeed = 1.0
    @AppStorage(Preferences.naturalScrolling) private var naturalScrolling = true
    @Environment(\.pageSwipeLock) private var swipeLock
    @AppStorage(Preferences.reactiveGrid) private var reactiveGrid = true
    @AppStorage(Preferences.padShowsScreen) private var padShowsScreen = false
    @AppStorage(Preferences.zoomLens) private var zoomLens = true
    @AppStorage(Preferences.followTyping) private var followTyping = true

    var body: some View {
        let p = palette
        VStack(alignment: .leading, spacing: 10) {
            DashboardTitle(text: "Screen & trackpad", palette: p)
            VStack(spacing: 0) {
                if session.displays.count > 1 {
                    pickerRow("Display", symbol: "display") {
                        Picker("Display", selection: Binding(get: { session.selectedDisplay ?? -1 },
                                                             set: { new in
                                                                 Haptics.choice()
                                                                 session.selectedDisplay = new < 0 ? nil : new
                                                             })) {
                            Text("All displays").tag(-1)
                            ForEach(Array(session.displays.enumerated()), id: \.offset) { index, display in
                                Text("Display \(index + 1) · \(display.label)").tag(index)
                            }
                        }
                    }
                }
                pickerRow("Screen page", symbol: screenInput.symbol) {
                    Picker("Screen page", selection: Binding(get: { screenInput }, set: { new in
                        Haptics.choice()
                        screenInput = new
                    })) {
                        Text("Touch").tag(InputMode.touch)
                        Text("Trackpad").tag(InputMode.trackpad)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label("Pointer speed", systemImage: "cursorarrow.motionlines")
                        .font(.subheadline).foregroundStyle(p.text)
                    HStack(spacing: 10) {
                        Image(systemName: "tortoise").foregroundStyle(p.secondary)
                        Slider(value: Binding(get: { pointerSpeed }, set: { new in
                            if (new * 10).rounded() != (pointerSpeed * 10).rounded() { Haptics.choice() }
                            pointerSpeed = new
                        }), in: 0.4...2.5) { swipeLock?.isHeld = $0 }
                        .blocksPageSwipe()
                        .tint(p.accent)
                        .accessibilityLabel("Pointer speed")
                        Image(systemName: "hare").foregroundStyle(p.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                divider
                toggle("Zoom to typing", symbol: "character.cursor.ibeam", isOn: $followTyping)
                toggle("Zoom lens", symbol: "magnifyingglass.circle", isOn: $zoomLens)
                toggle("Natural scrolling", symbol: "arrow.up.and.down", isOn: $naturalScrolling)
                toggle("Show screen above trackpad", symbol: "rectangle.tophalf.inset.filled", isOn: $padShowsScreen)
                toggle("Animated dot grid", symbol: "circle.grid.3x3", isOn: $reactiveGrid, last: true)
            }
            .paletteCard(p)
        }
    }

    private var divider: some View {
        Rectangle().fill(palette.stroke.opacity(0.5)).frame(height: 1).padding(.leading, 14)
    }

    private func pickerRow<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack {
                Label(title, systemImage: symbol).font(.subheadline).foregroundStyle(palette.text)
                Spacer()
                content().tint(palette.accent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            divider
        }
    }

    private func toggle(_ title: String, symbol: String, isOn: Binding<Bool>, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            Toggle(isOn: Binding(get: { isOn.wrappedValue }, set: { new in
                Haptics.choice()
                isOn.wrappedValue = new
            })) {
                Label(title, systemImage: symbol).font(.subheadline).foregroundStyle(palette.text)
            }
            .tint(palette.accent)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            if !last { divider }
        }
    }
}

/// Pick one display to show on its own, or all of them. Used on the Screen page,
/// above the trackpad, and on the Dashboard.
struct DisplayMenu: View {
    let session: VNCSession
    /// Spell out which display is showing, where an icon alone isn't obvious.
    var showsTitle = false

    var body: some View {
        Menu {
            Picker("Display", selection: Binding(get: { session.selectedDisplay ?? -1 },
                                                 set: { new in
                                                     Haptics.choice()
                                                     session.selectedDisplay = new < 0 ? nil : new
                                                 })) {
                Label("All displays", systemImage: "rectangle.3.group").tag(-1)
                ForEach(Array(session.displays.enumerated()), id: \.offset) { index, display in
                    Label("Display \(index + 1) · \(display.label)", systemImage: "display").tag(index)
                }
            }
            Button("Find displays again", systemImage: "arrow.clockwise") { session.scanDisplays() }
        } label: {
            let symbol = session.selectedDisplay == nil ? "rectangle.3.group" : "display"
            if showsTitle {
                Label(session.selectedDisplay.map { "Display \($0 + 1)" } ?? "All displays", systemImage: symbol)
                    .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: symbol)
            }
        }
        .accessibilityLabel("Displays")
        .accessibilityValue(session.selectedDisplay.map { "Display \($0 + 1)" } ?? "All displays")
    }
}

/// What's left on screen in full screen: the display picker and a way back, small
/// and faded so they stay out of the way of the Mac's menu bar.
/// The mic key next to the keyboard key: opens the dictation card.
struct DictateButton: View {
    let dictating: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: dictating ? "mic.fill" : "mic")
        }
        .accessibilityLabel(dictating ? "Close dictation" : "Dictate")
        .accessibilityHint("Say what to type on the Mac")
    }
}

private struct FullScreenControls: View {
    let session: VNCSession
    let onExit: () -> Void

    @Environment(\.skin) private var skin
    @State private var faded = false

    var body: some View {
        HStack(spacing: 6) {
            if session.displays.count > 1 {
                DisplayMenu(session: session)
            }
            Button(action: onExit) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
            }
            .accessibilityLabel("Exit full screen")
        }
        .buttonStyle(SkinKeyStyle(skin: skin))
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .opacity(faded ? 0.35 : 1)
        .task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(.easeOut(duration: 0.4)) { faded = true }
        }
        .onTapGesture {} // keeps taps on the capsule from reaching the screen
    }
}

struct RemoteScreenRepresentable: UIViewRepresentable {
    let session: VNCSession
    let framebufferSize: CGSize
    let cursor: CGImage?
    let hotspot: CGPoint
    let pointer: CGPoint
    let mode: InputMode
    let keyboardVisible: Bool
    let focusRect: CGRect?
    let focusStretch: CGFloat
    let typingFocus: CGRect?

    func makeUIView(context: Context) -> RemoteScreenContainer {
        RemoteScreenContainer(session: session)
    }

    func updateUIView(_ view: RemoteScreenContainer, context: Context) {
        view.mode = mode
        view.focusStretch = focusStretch
        view.focusRect = focusRect
        // Letterbox colour follows the skin, read from the environment that hosts this view.
        let backdrop = context.environment.skin.backgroundUIColor
        view.backgroundColor = backdrop
        view.framebufferView.layer.backgroundColor = backdrop.cgColor
        view.update(framebufferSize: framebufferSize, cursor: cursor, hotspot: hotspot, pointer: pointer)
        view.setKeyboardVisible(keyboardVisible)
        view.typingFocus = typingFocus
    }
}

struct StatsOverlay: View {
    let stats: SessionStats
    let framebufferSize: CGSize
    let renderPath: FrameRenderer.Path

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row("fb", "\(Int(framebufferSize.width))×\(Int(framebufferSize.height))")
            row("auth", stats.authType)
            row("auth asked", ms(stats.authAskedMs))
            row("connect", ms(stats.connectMs))
            row("1st frame", ms(stats.firstFrameMs))
            row("fps / upd", "\(stats.framesPerSecond) / \(stats.updatesPerSecond)")
            row("build", String(format: "%.1f avg  %.1f max ms", stats.buildMsAvg, stats.buildMsMax))
            row("worst main", String(format: "%.0f ms", stats.worstMainFrameMs))
            row("input→frame", "\(ms(stats.inputLatencyMs))  avg \(ms(stats.inputLatencyAvgMs))")
            row("memory", String(format: "%.0f MB", stats.memoryMB))
            row("cursor", stats.serverCursor ? "shape sent, drawn locally" : "painted by server")
            row("path", renderPath.label)
        }
        .font(.system(size: 10, design: .monospaced))
        .foregroundStyle(.white)
        .padding(8)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.white.opacity(0.55)).frame(width: 74, alignment: .leading)
            Text(value)
        }
    }

    private func ms(_ value: Double?) -> String {
        value.map { String(format: "%.0f ms", $0) } ?? "–"
    }
}
