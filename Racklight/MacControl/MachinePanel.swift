import SwiftUI

/// "Controls only" from a computer's long-press menu: power, volume, battery,
/// Bluetooth and the App Shelf over Remote Login, without opening the screen (handy
/// when Screen Sharing is off). In a session, the same controls are a page you swipe
/// to. Styled from the current skin's palette, so one panel serves every look.
struct MachinePanel: View {
    let machine: Machine
    let status: MachineStore.Status
    let connect: () -> Void
    /// Saves a username typed here back onto the machine.
    let onUsername: (String) -> Void

    @Environment(\.skin) private var skin
    @Environment(\.dismiss) private var dismiss
    @State private var controls: MacControls
    @State private var toast: FeelToastMessage?
    @State private var showingShelfEditor = false
    @State private var proRequest: ProRequest?
    @State private var showingTerminal = false
    @Environment(ProStore.self) private var pro

    init(machine: Machine, status: MachineStore.Status, connect: @escaping () -> Void,
         onUsername: @escaping (String) -> Void) {
        self.machine = machine
        self.status = status
        self.connect = connect
        self.onUsername = onUsername
        // One-time seed: the panel owns this connection for as long as it's open.
        _controls = State(initialValue: MacControls(machine: machine))
    }

    var body: some View {
        let p = skin.palette
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(p)

                    primaryActions(p)

                    if machine.kind == .mac, !pro.isPro {
                        ProLockCard(feature: .dashboard, palette: p) {
                            Haptics.open()
                            let online: Bool? = switch status {
                            case .online: true
                            case .offline: false
                            case .unknown: nil
                            }
                            proRequest = ProRequest(feature: .dashboard, machine: machine, online: online)
                        }
                    } else if machine.kind == .mac {
                        // Same order and hidden parts as this Mac's Dashboard.
                        MacControlsSection(controls: controls, palette: p,
                                           showingShelfEditor: $showingShelfEditor,
                                           onUsername: onUsername,
                                           parts: DashboardLayoutStore.load(machine.id).visible(isMac: true))
                    } else {
                        note(p, symbol: "info.circle",
                             text: "Power, volume, battery and app controls work with Macs. For \(machine.kind.label), connect to use its screen or the trackpad.")
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background { skin.backdrop(seed: machine.name) }
            .refreshable { await controls.refresh() }
            // The header already names the machine in the skin's type; no second title.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingShelfEditor) {
                ShelfEditor(controls: controls)
                    .preferredColorScheme(skin.colorScheme)
                    .presentationCornerRadius(skin.sheetCornerRadius)
            }
        }
        .feelToast($toast)
        .onChange(of: controls.notice) { _, notice in
            guard let notice else { return }
            toast = FeelToastMessage(notice.text, kind: notice.isError ? .error : .success)
            controls.clearNotice()
        }
        .proPaywall($proRequest)
        .fullScreenCover(isPresented: $showingTerminal) {
            TerminalScreen(machine: machine, host: machine.host, onUsername: onUsername)
        }
        .task(id: pro.isPro) {
            // The controls are part of Shellet Pro: no Remote Login connection without it.
            guard pro.isPro else { return }
            #if DEBUG
            // Canned data needs no password: skip the Keychain and Face ID.
            if UserDefaults.standard.bool(forKey: "rlMockMac") {
                if machine.kind == .mac { await controls.connect(password: "") }
                return
            }
            #endif
            // Macs with a saved password connect straight away (Face ID first).
            guard machine.kind == .mac, !machine.username.isEmpty,
                  CredentialVault.hasPassword(for: machine.id),
                  let password = await CredentialVault.password(for: machine.id, machineName: machine.name)
            else { return }
            await controls.connect(password: password)
        }
        .onDisappear { controls.disconnect() }
        .preferredColorScheme(skin.colorScheme)
        .tint(skin.tint)
    }

    // MARK: Pieces

    private func primaryActions(_ p: SkinPalette) -> some View {
        VStack(spacing: 10) {
            Button(action: connect) {
                Label("Connect", systemImage: "play.display")
                    .labelStyle(WideLabel())
            }
            .buttonStyle(PaletteTileButtonStyle(palette: p, filled: true))
            .accessibilityHint("Opens \(machine.name)'s trackpad, screen and controls")

            Button {
                Haptics.open()
                showingTerminal = true
            } label: {
                Label("Terminal", systemImage: "apple.terminal")
                    .labelStyle(WideLabel())
            }
            .buttonStyle(PaletteTileButtonStyle(palette: p))
            .accessibilityHint("Opens a terminal on \(machine.name) over SSH")
        }
    }

    private func header(_ p: SkinPalette) -> some View {
        HStack(spacing: 14) {
            MachineBadge(symbol: machine.symbolName, size: 58, mood: Hello.Mood(status))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(machine.name)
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
        var parts: [String] = []
        switch status {
        case .online(let ms): parts.append("Online · \(Int(ms.rounded())) ms")
        case .offline: parts.append("Offline")
        case .unknown: parts.append("Checking")
        }
        if let version = controls.system.macOSVersion { parts.append("macOS \(version)") }
        if let uptime = controls.system.uptime { parts.append("up \(uptime)") }
        return parts.joined(separator: " · ")
    }

    private func note(_ p: SkinPalette, symbol: String, text: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.subheadline)
            .foregroundStyle(p.secondary)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .paletteCard(p)
    }
}

/// Icon beside title, for the one wide action.
struct WideLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon.font(.system(size: 20, weight: .semibold))
            configuration.title
        }
        .padding(.vertical, 6)
    }
}

/// Icon over title, for the big panel buttons.
private struct StackedLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 6) {
            configuration.icon.font(.system(size: 22, weight: .semibold))
            configuration.title
        }
        .padding(.vertical, 12)
    }
}

// MARK: - Mac controls

/// Power, volume, battery, Bluetooth and the App Shelf for one Mac. Used by the
/// panel and by the session's Controls page.
struct MacControlsSection: View {
    /// The parts this section draws, in order (only the Remote Login ones apply).
    static let parts: [DashboardSection] = [.power, .sound, .brightness, .battery, .bluetooth, .appShelf]

    let controls: MacControls
    let palette: SkinPalette
    @Binding var showingShelfEditor: Bool
    let onUsername: (String) -> Void
    var parts: [DashboardSection] = MacControlsSection.parts
    /// Whether this one shows sign-in / connecting while Remote Login isn't ready.
    /// When the parts are spread around the Dashboard, only the first one does.
    var showsStatus = true

    @Environment(\.pageSwipeLock) private var swipeLock
    @State private var pendingPower: MacPowerAction?

    var body: some View {
        let p = palette
        switch controls.phase {
        case .idle where !showsStatus, .connecting where !showsStatus, .failed where !showsStatus:
            EmptyView()
        case .idle:
            ControlsSignIn(controls: controls, palette: p, onUsername: onUsername)
        case .connecting:
            HStack(spacing: 10) {
                ProgressView().tint(p.text)
                Text("Connecting over Remote Login…").font(.subheadline).foregroundStyle(p.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .paletteCard(p)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 12) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    .foregroundStyle(p.text)
                ControlsSignIn(controls: controls, palette: p, onUsername: onUsername, compact: true)
            }
            .padding(16)
            .paletteCard(p)
        case .ready:
            VStack(alignment: .leading, spacing: 18) {
                ForEach(parts.filter(Self.parts.contains)) { part in
                    switch part {
                    case .power: power(p)
                    case .sound:
                        if controls.volume != nil || !controls.audioOutputs.isEmpty || !controls.monitorSpeakers.isEmpty { soundCard(p) }
                    case .brightness:
                        if !controls.displays.isEmpty || !controls.brightnessAvailable { brightnessCard(p) }
                    case .battery:
                        if let battery = controls.battery { batteryCard(p, battery) }
                    case .bluetooth: bluetoothCard(p)
                    case .appShelf: shelfCard(p)
                    default: EmptyView()
                    }
                }
            }
        }
    }

    // MARK: Power

    private func power(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Power", palette: p)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(MacPowerAction.allCases) { action in
                    Button {
                        if action.needsConfirmation {
                            Haptics.warning()
                            pendingPower = action
                        } else {
                            Task { await controls.perform(action) }
                        }
                    } label: {
                        Label(action.title, systemImage: action.symbol)
                            .labelStyle(StackedLabel())
                    }
                    .buttonStyle(PaletteTileButtonStyle(palette: p, tint: action == .shutDown ? p.danger : nil))
                    // Anchored to the button that asked, so the prompt points at it.
                    .confirmationDialog("\(action.title) \(controls.machine.name)?",
                                        isPresented: Binding(get: { pendingPower == action },
                                                             set: { if !$0 { pendingPower = nil } }),
                                        titleVisibility: .visible) {
                        Button(action.title, role: .destructive) {
                            Task { await controls.perform(action) }
                        }
                    } message: {
                        Text("Apps on the Mac will be asked to quit. Unsaved work can stop it.")
                    }
                    .accessibilityHint(action == .displayOff
                                       ? "Turns the display off. The Mac locks if it asks for a password after the display sleeps."
                                       : "")
                }
            }
        }
    }

    // MARK: Volume

    /// Where the sound plays, and how loud. The output picker works when the Mac has
    /// the developer tools or SwitchAudioSource (see `MacCommands.audioOutputs`).
    private func soundCard(_ p: SkinPalette) -> some View {
        let volume = controls.volume ?? MacVolume(level: nil, muted: false)
        let current = controls.currentOutput
        // macOS can't set an HDMI/DisplayPort output's volume, but m1ddc can set the
        // monitor's own: that slider stands in when the Mac plays through it.
        let playingMonitor = volume.level == nil
            ? controls.monitorSpeakers.first { $0.name == current?.name } : nil
        let otherMonitors = controls.monitorSpeakers.filter { $0.id != playingMonitor?.id }
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Sound", palette: p)
            VStack(spacing: 0) {
                if !controls.audioOutputs.isEmpty {
                    outputPicker(p, current: current)
                    Rectangle().fill(p.stroke.opacity(0.5)).frame(height: 1).padding(.leading, 14)
                }

                HStack(spacing: 12) {
                    if let level = volume.level {
                        Button {
                            Task { await controls.toggleMute() }
                        } label: {
                            Image(systemName: volume.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width: 28)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(p.text)
                        .accessibilityLabel(volume.muted ? "Unmute" : "Mute")

                        Slider(value: Binding(get: { Double(level) },
                                              set: { new in
                                                  let next = Int(new.rounded())
                                                  // A tick at every 10%, like detents on a knob.
                                                  if next / 10 != level / 10 { Haptics.choice() }
                                                  controls.setVolume(next)
                                              }),
                               in: 0...100, step: 1) { swipeLock?.isHeld = $0 }
                            .blocksPageSwipe()
                            .tint(p.accent)
                            .accessibilityLabel("Mac volume")
                        Text("\(level)%")
                            .font(p.monoFont)
                            .foregroundStyle(p.secondary)
                            .frame(width: 42, alignment: .trailing)
                            .contentTransition(.numericText())
                    } else if playingMonitor == nil {
                        Label(noVolumeText(current), systemImage: "speaker.slash")
                            .font(.footnote)
                            .foregroundStyle(p.secondary)
                    }
                }
                .padding(playingMonitor == nil ? 14 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)

                if let playingMonitor {
                    monitorVolumeRow(p, playingMonitor, caption: "Volume on the monitor")
                }
                ForEach(otherMonitors) { monitor in
                    Rectangle().fill(p.stroke.opacity(0.5)).frame(height: 1).padding(.leading, 14)
                    monitorVolumeRow(p, monitor, caption: "\(monitor.name) speakers")
                }
            }
            .paletteCard(p)
            .sensoryFeedback(.selection, trigger: volume.muted) { _, _ in Haptics.isEnabled }
            .animation(Feel.swap, value: volume.level == nil)

            if soundNeedsTools {
                toolsOffer(p, "To choose where the Mac plays sound from here, install Shellet Tools on it.")
            } else if controls.audioTool == .unavailable && controls.volume?.level == nil {
                Text("To switch where the sound plays from here, install Xcode's Command Line Tools on the Mac (xcode-select --install) or SwitchAudioSource (brew install switchaudio-osx).")
                    .font(.caption)
                    .foregroundStyle(p.secondary)
            }
        }
    }

    /// A slider for each display macOS can set (the built-in screen); the others are
    /// named with where to change them.
    private func brightnessCard(_ p: SkinPalette) -> some View {
        let adjustable = controls.displays.filter { $0.brightness != nil }
        let fixed = controls.displays.filter { $0.brightness == nil }
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Brightness", palette: p)
            VStack(spacing: 0) {
                ForEach(Array(adjustable.enumerated()), id: \.element.id) { index, display in
                    VStack(spacing: 0) {
                        if index > 0 { Rectangle().fill(p.stroke.opacity(0.5)).frame(height: 1).padding(.leading, 14) }
                        brightnessRow(p, display)
                    }
                }
                if !fixedText(fixed).isEmpty {
                    if !adjustable.isEmpty { Rectangle().fill(p.stroke.opacity(0.5)).frame(height: 1).padding(.leading, 14) }
                    Label(fixedText(fixed), systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(p.secondary)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .paletteCard(p)

            if brightnessNeedsTools || (controls.toolsOutdated && controls.toolsChecked) {
                toolsOffer(p, controls.toolsOutdated
                           ? "A newer Shellet Tools comes with this version of Shellet."
                           : "To set this Mac's built-in display and monitors from here, install Shellet Tools on it.")
            } else if controls.toolsChecked {
                toolsFooter(p)
            }
        }
    }

    // MARK: Racklight Tools

    /// Brightness needs the tool: no way to set the built-in display, or monitors
    /// that only DDC could reach.
    private var brightnessNeedsTools: Bool {
        guard controls.toolsChecked, controls.toolsVersion == nil else { return false }
        return !controls.brightnessAvailable || (!controls.hasM1ddc && controls.displays.contains { $0.brightness == nil })
    }

    private var soundNeedsTools: Bool {
        controls.toolsChecked && controls.toolsVersion == nil && controls.audioTool == .unavailable
    }

    private func toolsOffer(_ p: SkinPalette, _ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(reason, systemImage: "wrench.and.screwdriver")
                .font(.footnote.weight(.medium))
                .foregroundStyle(p.text)
            Text("Shellet copies a small tool (\(RacklightTools.archiveSize)) to ~/Library/Application Support/Shellet on the Mac. No admin password, nothing running in the background: it runs only when Shellet asks, and you can remove it here.")
                .font(.caption)
                .foregroundStyle(p.secondary)
            Button {
                Haptics.open()
                Task { await controls.installTools() }
            } label: {
                Label(controls.isInstallingTools ? "Installing…"
                      : controls.toolsVersion == nil ? "Install Shellet Tools" : "Update Shellet Tools",
                      systemImage: "arrow.down.circle")
                    .labelStyle(WideLabel())
            }
            .buttonStyle(PaletteTileButtonStyle(palette: p, filled: true))
            .disabled(controls.isInstallingTools)
        }
        .padding(14)
        .paletteCard(p)
    }

    /// Under the Brightness card: whether Racklight Tools is in use, with Remove; or,
    /// when this Mac manages without it (developer tools and m1ddc installed), a
    /// quiet offer, since the tool is faster and doesn't depend on them.
    private func toolsFooter(_ p: SkinPalette) -> some View {
        HStack(spacing: 8) {
            if controls.toolsVersion != nil {
                Label("Using Shellet Tools on this Mac", systemImage: "checkmark.seal")
                    .font(.caption)
                    .foregroundStyle(p.secondary)
                Spacer(minLength: 8)
                Menu {
                    Button("Remove from this Mac", systemImage: "trash", role: .destructive) {
                        Task { await controls.removeTools() }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(p.secondary)
                        .frame(width: 32, height: 28)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Shellet Tools options")
            } else {
                Label("Faster controls with Shellet Tools (\(RacklightTools.archiveSize), removable)", systemImage: "wrench.and.screwdriver")
                    .font(.caption)
                    .foregroundStyle(p.secondary)
                Spacer(minLength: 8)
                Button(controls.isInstallingTools ? "Installing…" : "Install") {
                    Haptics.open()
                    Task { await controls.installTools() }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(p.accent)
                .disabled(controls.isInstallingTools)
            }
        }
        .padding(.horizontal, 4)
    }

    private func brightnessRow(_ p: SkinPalette, _ display: MacDisplay) -> some View {
        let level = display.brightness ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            if controls.displays.count > 1 {
                Text(display.name).font(.caption).foregroundStyle(p.secondary)
            }
            HStack(spacing: 12) {
                Image(systemName: "sun.min").foregroundStyle(p.secondary).frame(width: 22)
                Slider(value: Binding(get: { level }, set: { new in
                    // A tick at every 10%, like the brightness keys' steps.
                    if Int(new * 10) != Int(level * 10) { Haptics.choice() }
                    controls.setBrightness(new, for: display)
                }), in: 0...1) { swipeLock?.isHeld = $0 }
                .blocksPageSwipe()
                .tint(p.accent)
                .accessibilityLabel("\(display.name) brightness")
                .accessibilityValue("\(Int((level * 100).rounded())) percent")
                Image(systemName: "sun.max.fill").foregroundStyle(p.text).frame(width: 22)
                Text("\(Int((level * 100).rounded()))%")
                    .font(p.monoFont)
                    .foregroundStyle(p.secondary)
                    .frame(width: 42, alignment: .trailing)
                    .contentTransition(.numericText())
            }
        }
        .padding(14)
    }

    /// A monitor's own speaker volume, set over DDC with m1ddc.
    private func monitorVolumeRow(_ p: SkinPalette, _ monitor: MacDisplay, caption: String) -> some View {
        let level = monitor.volume ?? 0
        let percent = Int((level * 100).rounded())
        return VStack(alignment: .leading, spacing: 6) {
            Text(caption).font(.caption).foregroundStyle(p.secondary)
            HStack(spacing: 12) {
                Image(systemName: "tv.and.mediabox")
                    .foregroundStyle(p.text)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Slider(value: Binding(get: { level }, set: { new in
                    // A tick at every 10%, like the Mac's own volume slider here.
                    if Int(new * 10) != Int(level * 10) { Haptics.choice() }
                    controls.setMonitorVolume(new, for: monitor)
                }), in: 0...1) { swipeLock?.isHeld = $0 }
                .blocksPageSwipe()
                .tint(p.accent)
                .accessibilityLabel("\(monitor.name) volume")
                .accessibilityValue("\(percent) percent")
                Text("\(percent)%")
                    .font(p.monoFont)
                    .foregroundStyle(p.secondary)
                    .frame(width: 42, alignment: .trailing)
                    .contentTransition(.numericText())
            }
        }
        .padding(14)
    }

    private func fixedText(_ fixed: [MacDisplay]) -> String {
        var parts: [String] = []
        if !controls.brightnessAvailable && !controls.displays.contains(where: \.isMonitor) && !brightnessNeedsTools {
            parts.append("Changing brightness from here needs Xcode's Command Line Tools on the Mac (xcode-select --install).")
        }
        if !fixed.isEmpty {
            let names = fixed.map(\.name).joined(separator: " and ")
            if controls.hasM1ddc {
                parts.append("\(names) \(fixed.count == 1 ? "doesn't" : "don't") take brightness commands over the cable (Sidecar never does): use \(fixed.count == 1 ? "its" : "their") own controls.")
            } else if brightnessNeedsTools {
                parts.append("\(names) \(fixed.count == 1 ? "sets its" : "set their") own brightness for now. Sidecar follows the iPad.")
            } else {
                parts.append("\(names) \(fixed.count == 1 ? "sets its" : "set their") own brightness. To dim monitors from here on an Apple silicon Mac, install m1ddc on it (brew install m1ddc). Sidecar follows the iPad.")
            }
        }
        return parts.joined(separator: " ")
    }

    private func outputPicker(_ p: SkinPalette, current: AudioOutput?) -> some View {
        Menu {
            Picker("Plays on", selection: Binding(get: { current?.id ?? -1 }, set: { id in
                guard let output = controls.audioOutputs.first(where: { $0.id == id }) else { return }
                Haptics.choice()
                Task { await controls.switchOutput(to: output) }
            })) {
                ForEach(controls.audioOutputs) { output in
                    Label(output.hasVolume == false ? "\(output.name) · no volume control" : output.name,
                          systemImage: symbol(for: output)).tag(output.id)
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: current.map(symbol(for:)) ?? "hifispeaker")
                    .frame(width: 28)
                    .foregroundStyle(p.text)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Plays on").font(.caption).foregroundStyle(p.secondary)
                    Text(current?.name ?? "Choose an output")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(p.text)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if controls.isSwitchingOutput {
                    ProgressView().controlSize(.small).tint(p.text)
                } else {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(p.secondary)
                }
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .disabled(controls.audioTool == .unavailable || controls.isSwitchingOutput)
        .accessibilityLabel("Sound plays on \(current?.name ?? "unknown")")
        .accessibilityHint("Choose where the Mac plays sound")
    }

    private func noVolumeText(_ current: AudioOutput?) -> String {
        if let current, current.hasVolume == false {
            return "\(current.name) has no volume control in macOS (HDMI and DisplayPort outputs don't). Switch where the sound plays to change the volume here."
        }
        return "This output's volume can't be set remotely."
    }

    private func symbol(for output: AudioOutput) -> String {
        let name = output.name.lowercased()
        if ["airpods", "headphone", "beats", "buds"].contains(where: name.contains) { return "headphones" }
        if output.hasVolume == false { return "tv" }
        if name.contains("speaker") { return "speaker.wave.2" }
        return "hifispeaker"
    }

    // MARK: Battery

    private func batteryCard(_ p: SkinPalette, _ battery: MacBattery) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Battery", palette: p)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(battery.percent)%")
                        .font(p.titleFont)
                        .foregroundStyle(p.text)
                        .contentTransition(.numericText())
                    if battery.isCharging {
                        Label("Charging", systemImage: "bolt.fill").font(.footnote).foregroundStyle(p.secondary)
                    } else if battery.isFull {
                        Label("Charged", systemImage: "powerplug.fill").font(.footnote).foregroundStyle(p.secondary)
                    }
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(p.stroke.opacity(0.35))
                        Capsule().fill(battery.percent <= 20 ? p.danger : p.accent)
                            .frame(width: proxy.size.width * CGFloat(battery.percent) / 100)
                    }
                }
                .frame(height: 8)
                .accessibilityHidden(true)
                HStack(spacing: 18) {
                    if let cycles = battery.cycleCount { fact(p, "Cycle count", "\(cycles)") }
                    if let condition = battery.condition { fact(p, "Condition", condition) }
                    if let capacity = battery.maximumCapacity { fact(p, "Max capacity", capacity) }
                }
            }
            .padding(14)
            .paletteCard(p)
        }
    }

    private func fact(_ p: SkinPalette, _ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).textCase(.uppercase).foregroundStyle(p.secondary)
            Text(value).font(p.monoFont.weight(.semibold)).foregroundStyle(p.text)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Bluetooth

    private func bluetoothCard(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Bluetooth", palette: p)
            VStack(spacing: 0) {
                if controls.bluetooth.isEmpty {
                    Text("No Bluetooth devices paired with this Mac.")
                        .font(.footnote).foregroundStyle(p.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                ForEach(Array(controls.bluetooth.enumerated()), id: \.element.id) { index, device in
                    VStack(spacing: 0) {
                        if index > 0 { Rectangle().fill(p.stroke.opacity(0.5)).frame(height: 1).padding(.leading, 50) }
                        HStack(spacing: 12) {
                            Image(systemName: device.symbol)
                                .frame(width: 24)
                                .foregroundStyle(device.isConnected ? p.text : p.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(device.name).font(.subheadline.weight(.medium)).foregroundStyle(p.text).lineLimit(1)
                                Text(device.isConnected ? "Connected" : "Not connected")
                                    .font(.caption).foregroundStyle(p.secondary)
                            }
                            Spacer(minLength: 8)
                            if let level = device.battery {
                                Label("\(level)%", systemImage: batterySymbol(level))
                                    .font(p.monoFont)
                                    .foregroundStyle(level <= 20 ? p.danger : p.secondary)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .paletteCard(p)
            Text("Shown from the Mac's Bluetooth settings. Connect and disconnect on the Mac.")
                .font(.caption)
                .foregroundStyle(p.secondary)
        }
    }

    private func batterySymbol(_ level: Int) -> String {
        switch level {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }

    // MARK: App Shelf

    private func shelfCard(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(text: "App Shelf", palette: p)
                Spacer()
                Button(controls.shelf.isEmpty ? "Add apps" : "Edit") { showingShelfEditor = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(p.text)
            }
            if controls.shelf.isEmpty {
                Text("Pin the Mac apps you open most, then open them from here with one tap.")
                    .font(.footnote)
                    .foregroundStyle(p.secondary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .paletteCard(p)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 10) {
                    ForEach(controls.shelfApps) { app in
                        Button {
                            Task { await controls.launch(app) }
                        } label: {
                            VStack(spacing: 6) {
                                AppMonogram(name: app.name, palette: p)
                                Text(app.name).font(.caption).lineLimit(1)
                            }
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(PaletteTileButtonStyle(palette: p))
                        .accessibilityLabel("Open \(app.name) on the Mac")
                    }
                }
            }
        }
    }
}

/// Username and password for Remote Login, when there's no saved password.
private struct ControlsSignIn: View {
    let controls: MacControls
    let palette: SkinPalette
    let onUsername: (String) -> Void
    var compact = false

    @State private var username = ""
    @State private var password = ""
    @State private var remember = true

    var body: some View {
        let p = palette
        VStack(alignment: .leading, spacing: 12) {
            if !compact {
                SectionLabel(text: "Mac controls", palette: p)
                Text("Power, volume, battery, Bluetooth and an App Shelf, over Remote Login. On the Mac: System Settings › General › Sharing › Remote Login.")
                    .font(.footnote)
                    .foregroundStyle(p.secondary)
            }
            if controls.machine.username.isEmpty {
                TextField("Mac account name", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(10)
                    .paletteCard(p, fill: p.background)
            }
            SecureField("Mac password", text: $password)
                .textContentType(.password)
                .padding(10)
                .paletteCard(p, fill: p.background)
                .onSubmit(turnOn)
            Toggle("Remember password", isOn: $remember)
                .font(.subheadline)
                .foregroundStyle(p.text)
                .tint(p.accent)
            Button(action: turnOn) {
                Text("Turn on controls").frame(maxWidth: .infinity)
            }
            .buttonStyle(PaletteTileButtonStyle(palette: p, filled: true))
            .disabled(password.isEmpty || (controls.machine.username.isEmpty && username.isEmpty))
        }
        .padding(compact ? 0 : 16)
        .background { if !compact { Color.clear.paletteCard(p) } }
    }

    private func turnOn() {
        guard !password.isEmpty else { return }
        if controls.machine.username.isEmpty {
            onUsername(username.trimmingCharacters(in: .whitespaces))
        }
        if remember { CredentialVault.save(password, for: controls.machine.id) }
        let typed = password
        Task { await controls.connect(password: typed, username: username) }
    }
}

struct SectionLabel: View {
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

/// First letter of an app, as a stand-in for its icon (icons would mean copying
/// files off the Mac).
private struct AppMonogram: View {
    let name: String
    let palette: SkinPalette

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: 20, weight: .bold, design: .rounded))
            .foregroundStyle(palette.onAccent)
            .frame(width: 40, height: 40)
            .background(palette.accent, in: RoundedRectangle(cornerRadius: min(palette.radius, 10), style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Pick which Mac apps sit on the App Shelf.
struct ShelfEditor: View {
    let controls: MacControls

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List(filtered) { app in
                Button {
                    controls.togglePinned(app)
                } label: {
                    HStack {
                        Text(app.name)
                        Spacer()
                        Image(systemName: controls.isPinned(app) ? "pin.fill" : "pin")
                            .foregroundStyle(controls.isPinned(app) ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    }
                }
                .foregroundStyle(.primary)
                .accessibilityAddTraits(controls.isPinned(app) ? .isSelected : [])
            }
            .overlay {
                if controls.apps.isEmpty {
                    ContentUnavailableView("No apps found", systemImage: "app.dashed",
                                           description: Text("Pull to refresh the panel and try again."))
                }
            }
            .searchable(text: $search, prompt: "Search Mac apps")
            .navigationTitle("App Shelf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sensoryFeedback(.selection, trigger: controls.shelf) { _, _ in Haptics.isEnabled }
        }
    }

    private var filtered: [MacApp] {
        let trimmed = search.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? controls.apps : controls.apps.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }
}
