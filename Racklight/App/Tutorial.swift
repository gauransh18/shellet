import Network
import SwiftUI
import UIKit

/// First-launch tutorial, also opened from Config: the two switches to turn on on
/// the Mac (watching the network so each one ticks as the user flips it), then how
/// the pages and keys work, ending on the Mac it found.
struct TutorialView: View {
    enum Mode { case firstLaunch, revisit }

    let mode: Mode
    let onFinish: () -> Void

    @Environment(\.skin) private var skin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Step = .welcome
    @State private var scanner = MacScanner()
    @State private var preview: SessionPage = .trackpad
    @State private var arrived = false
    /// Finger offset while swiping between steps.
    @State private var drag: CGFloat = 0

    enum Step: Int, CaseIterable {
        case welcome, screenSharing, remoteLogin, pages, typing, ready
    }

    var body: some View {
        let p = skin.palette
        VStack(spacing: 0) {
            header(p)
            // All pages side by side, slid into place: follows the finger, and the
            // shown page can never drift from `step` (a paged TabView can when
            // Next is tapped quickly).
            GeometryReader { proxy in
                let width = proxy.size.width
                HStack(spacing: 0) {
                    ForEach(Step.allCases, id: \.self) { s in
                        ScrollView {
                            page(s, p)
                                .frame(maxWidth: 520, alignment: .leading)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 12)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(width: width)
                        .accessibilityHidden(s != step)
                    }
                }
                .frame(width: width, alignment: .leading)
                .offset(x: -CGFloat(step.rawValue) * width + drag)
                .simultaneousGesture(swipe(width: width))
            }
            .clipped()

            Button(action: advance) {
                Text(primaryTitle).frame(maxWidth: .infinity)
            }
            .buttonStyle(SkinPrimaryStyle(skin: skin))
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .frame(maxWidth: 520)
        }
        .foregroundStyle(p.text)
        .background(skin.background.ignoresSafeArea())
        .onChange(of: step) { _, now in
            Haptics.choice()
            // Look for the Mac from the Screen Sharing step on: that's where iOS asks
            // about the local network, right after the step says why.
            if now.rawValue >= Step.screenSharing.rawValue { scanner.start() }
        }
        .onAppear { arrived = true }
        .onDisappear { scanner.stop() }
    }

    // MARK: Chrome

    private func header(_ p: SkinPalette) -> some View {
        HStack(spacing: 12) {
            Button {
                go(Step(rawValue: step.rawValue - 1) ?? .welcome)
            } label: {
                Image(systemName: "chevron.left").font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .opacity(step == .welcome ? 0 : 1)
            .disabled(step == .welcome)
            .accessibilityLabel("Back")

            HStack(spacing: 4) {
                ForEach(Step.allCases, id: \.self) { s in
                    Capsule()
                        .fill(s.rawValue <= step.rawValue ? p.accent : p.secondary.opacity(0.25))
                        .frame(height: 4)
                }
            }
            .animation(reduceMotion ? Feel.reduced : Feel.swap, value: step)
            .accessibilityElement()
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")

            Button(mode == .revisit ? "Close" : "Skip", action: onFinish)
                .font(.subheadline.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .opacity(step == .ready ? 0 : 1)
                .disabled(step == .ready)
        }
        .foregroundStyle(p.secondary)
        .padding(.horizontal, 12)
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: "Set up my Mac"
        case .screenSharing: scanner.screenSharing.isEmpty ? "Next" : "It's on"
        case .remoteLogin: "Next"
        case .pages, .typing: "Next"
        case .ready:
            mode == .revisit ? "Done"
                : scanner.screenSharing.isEmpty ? "Continue"
                : scanner.screenSharing.count == 1 ? "Go to my Mac" : "Go to my Macs"
        }
    }

    private func advance() {
        guard let next = Step(rawValue: step.rawValue + 1) else {
            Haptics.success()
            onFinish()
            return
        }
        go(next)
    }

    private func go(_ target: Step) {
        withAnimation(reduceMotion ? Feel.reduced : Feel.panel) {
            step = target
            drag = 0
        }
    }

    /// Swipe between steps: 1:1 with the finger, resisting past the ends, and the
    /// flick's speed decides whether it moves on.
    private func swipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let x = value.translation.width
                let pastEnd = (step == .welcome && x > 0) || (step == .ready && x < 0)
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { drag = pastEnd ? x / (1 + abs(x) / (width * 0.4)) * 0.6 : x }
            }
            .onEnded { value in
                let projected = value.predictedEndTranslation.width
                var index = step.rawValue
                if projected < -width * 0.35 { index += 1 }
                if projected > width * 0.35 { index -= 1 }
                go(Step(rawValue: min(max(index, 0), Step.allCases.count - 1)) ?? step)
            }
    }

    // MARK: Pages

    @ViewBuilder
    private func page(_ s: Step, _ p: SkinPalette) -> some View {
        switch s {
        case .welcome: welcome(p)
        case .screenSharing: screenSharing(p)
        case .remoteLogin: remoteLogin(p)
        case .pages: pages(p)
        case .typing: typing(p)
        case .ready: ready(p)
        }
    }

    private func welcome(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 18) {
                // The crab says hi to the Mac across the room.
                Mascot(pose: .wave, size: 112, arrives: false)
                    .offset(x: arrived || reduceMotion ? 0 : -24)
                Image(systemName: "wave.3.right")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(p.accent)
                    .opacity(arrived ? 1 : 0)
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 72, weight: .light))
                    .offset(x: arrived || reduceMotion ? 0 : 24)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
            .paletteCard(p)
            .animation(reduceMotion ? Feel.reduced : Feel.panel.delay(0.1), value: arrived)
            .accessibilityHidden(true)

            title("Your Mac, from your iPhone", p)
            support("Turn on two switches on your Mac, then use its screen, a trackpad, and its brightness, sound and power from here.", p)
        }
    }

    private func screenSharing(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            title("Turn on Screen Sharing", p)
            support("This lets Shellet see and control your Mac's screen.", p)
            steps(["On your Mac, open System Settings › General › Sharing.",
                   "Turn on Screen Sharing."], p)
            support("When you connect, you sign in with your Mac's username and password.", p, small: true)
            liveCard(p) {
                if scanner.screenSharing.isEmpty {
                    searching("Looking for your Mac on this Wi-Fi…",
                              note: "If your iPhone asks to find devices on your network, tap Allow, so Shellet can see your Mac.", p)
                } else {
                    ForEach(scanner.screenSharing, id: \.self) { name in
                        found(name, "Screen Sharing is on", p)
                    }
                }
            }
        }
    }

    private func remoteLogin(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                title("Turn on Remote Login", p)
                Spacer(minLength: 8)
                Text("Optional")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(p.secondary.opacity(0.18), in: Capsule())
                    .foregroundStyle(p.secondary)
            }
            support("It unlocks the Dashboard: brightness, volume, sound output, battery, sleep and restart. The screen and trackpad work without it.", p)
            steps(["In the same Sharing settings, turn on Remote Login."], p)
            support("For monitor brightness and switching speakers, the Dashboard can later install Shellet Tools on your Mac. It's small, and you can remove it any time.", p, small: true)
            liveCard(p) {
                if scanner.screenSharing.isEmpty && scanner.remoteLogin.isEmpty {
                    searching("Looking for your Mac…", note: nil, p)
                } else {
                    ForEach(scanner.macs, id: \.self) { name in
                        if scanner.remoteLogin.contains(name) {
                            found(name, "Remote Login is on", p)
                        } else {
                            waiting(name, "Remote Login is off", p)
                        }
                    }
                }
            }
        }
    }

    private func pages(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            title("Swipe between three pages", p)
            support("Once you're connected, swipe or tap the bar at the top.", p)
            HStack(spacing: 6) {
                ForEach(SessionPage.allCases, id: \.self) { page in
                    Button {
                        Haptics.choice()
                        withAnimation(reduceMotion ? Feel.reduced : Feel.swap) { preview = page }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: page.symbol).font(.system(size: 18, weight: .semibold))
                            Text(page.title).font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .foregroundStyle(preview == page ? p.onAccent : p.text)
                        .background(preview == page ? p.accent : p.surface,
                                    in: RoundedRectangle(cornerRadius: min(p.radius, 12), style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(preview == page ? .isSelected : [])
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(tips(for: preview), id: \.self) { tip in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: tip.symbol)
                            .foregroundStyle(p.accent)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        Text(tip.text).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.subheadline)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .paletteCard(p)
            .id(preview)
            .transition(.opacity)
        }
    }

    private func typing(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            title("Type three ways", p)
            support("These keys sit at the bottom of the Trackpad and Screen pages.", p)
            VStack(spacing: 14) {
                keyRow("keyboard", "Keyboard",
                       "Brings up the iPhone keyboard. What you type goes to the Mac.", p)
                keyRow("mic", "Dictation",
                       "Tap the mic and talk. Check the words, then tap Type.", p)
                keyRow("command", "Modifier keys",
                       "Shows ⌃ ⌥ ⇧ ⌘ and Tab. Tap one for the next key (⌘, then C), double-tap to hold.", p)
            }
        }
    }

    private func ready(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            // Found a Mac: the crab's screen is on. None yet: it's dozing until one shows up.
            Mascot(pose: scanner.screenSharing.isEmpty ? .sleep : .hello, size: 110)
                .frame(maxWidth: .infinity)
                .animation(Feel.swap, value: scanner.screenSharing.isEmpty)
            if scanner.screenSharing.isEmpty {
                title("Let's find your Mac", p)
                support("Check that Screen Sharing is on and your iPhone is on the same Wi-Fi as the Mac. You can also add a Mac by its address.", p)
            } else {
                title(scanner.screenSharing.count == 1 ? "Your Mac is ready" : "Your Macs are ready", p)
                support(scanner.screenSharing.count == 1
                        ? "Tap it on the next screen and sign in with your Mac's username and password."
                        : "Tap one on the next screen and sign in with that Mac's username and password.", p)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(scanner.screenSharing, id: \.self) { name in
                        VStack(alignment: .leading, spacing: 6) {
                            Label(name, systemImage: "laptopcomputer").font(.headline)
                            HStack(spacing: 6) {
                                chip("Screen Sharing", on: true, p)
                                chip("Remote Login", on: scanner.remoteLogin.contains(name), p)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .paletteCard(p)
            }
            keyRow("globe", "Away from home",
                   "Install Tailscale on the Mac and this iPhone, then add the Mac's Tailscale address when you edit it.", p)
            if mode == .revisit {
                support("You can open this again any time from Config.", p, small: true)
            }
        }
    }

    // MARK: Pieces

    private func title(_ text: String, _ p: SkinPalette) -> some View {
        Text(text)
            .font(p.titleFont)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func support(_ text: String, _ p: SkinPalette, small: Bool = false) -> some View {
        Text(text)
            .font(small ? .footnote : .body)
            .foregroundStyle(p.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func steps(_ lines: [String], _ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(p.onAccent)
                        .frame(width: 24, height: 24)
                        .background(p.accent, in: Circle())
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .paletteCard(p)
    }

    private func liveCard<Content: View>(_ p: SkinPalette, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if scanner.denied {
                Text("Shellet can't look on your network. Turn on Local Network for Shellet in Settings › Privacy & Security.")
                    .font(.footnote)
                    .foregroundStyle(p.danger)
                    .fixedSize(horizontal: false, vertical: true)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { UIApplication.shared.open(url) }
                        .font(.footnote.weight(.semibold))
                }
            } else {
                content()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(p.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: p.radius, style: .continuous))
        .animation(reduceMotion ? Feel.reduced : Feel.swap, value: scanner.screenSharing)
        .animation(reduceMotion ? Feel.reduced : Feel.swap, value: scanner.remoteLogin)
    }

    private func searching(_ text: String, note: String?, _ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ProgressView()
                Text(text).font(.subheadline)
            }
            if let note {
                Text(note).font(.footnote).foregroundStyle(p.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func found(_ name: String, _ detail: String, _ p: SkinPalette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(p.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(p.secondary)
            }
        }
        .transition(.opacity)
        .accessibilityElement(children: .combine)
    }

    private func waiting(_ name: String, _ detail: String, _ p: SkinPalette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.dashed").foregroundStyle(p.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(p.secondary)
            }
        }
        .transition(.opacity)
        .accessibilityElement(children: .combine)
    }

    private func chip(_ text: String, on: Bool, _ p: SkinPalette) -> some View {
        Label(text, systemImage: on ? "checkmark" : "minus")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(on ? p.onAccent : p.secondary)
            .background(on ? p.accent : p.secondary.opacity(0.18), in: Capsule())
            .accessibilityLabel("\(text) \(on ? "on" : "off")")
    }

    private func keyRow(_ symbol: String, _ name: String, _ detail: String, _ p: SkinPalette) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 48, height: 40)
                .paletteCard(p)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(p.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private struct Tip: Hashable {
        let symbol: String
        let text: String
    }

    private func tips(for page: SessionPage) -> [Tip] {
        switch page {
        case .dashboard: [
            Tip(symbol: "sun.max", text: "Brightness for every display"),
            Tip(symbol: "speaker.wave.2", text: "Volume, and which speakers play"),
            Tip(symbol: "battery.75percent", text: "Battery for the Mac and its accessories"),
            Tip(symbol: "power", text: "Sleep, restart and shut down"),
        ]
        case .trackpad: [
            Tip(symbol: "hand.point.up.left", text: "One finger moves the pointer; tap to click"),
            Tip(symbol: "hand.tap", text: "Two-finger tap to right-click; two fingers to scroll"),
            Tip(symbol: "hand.draw", text: "Hold, then move, to drag"),
            Tip(symbol: "rectangle.3.group", text: "Three fingers for Mission Control and Spaces"),
        ]
        case .screen: [
            Tip(symbol: "hand.point.up", text: "Tap where you want to click"),
            Tip(symbol: "arrow.up.left.and.arrow.down.right", text: "Pinch to zoom in on small text"),
            Tip(symbol: "hand.tap", text: "Two-finger tap to right-click; two fingers to scroll"),
            Tip(symbol: "cursorarrow", text: "Prefer a pointer? Pick trackpad mode under Control with, in the keys or ⋯"),
        ]
        }
    }
}

/// Watches the local network for Macs with Screen Sharing (`_rfb._tcp`) and
/// Remote Login (`_ssh._tcp`) turned on, by computer name.
@MainActor @Observable
final class MacScanner {
    private(set) var screenSharing: [String] = []
    private(set) var remoteLogin: Set<String> = []
    /// Local network access is off for Racklight (or browsing failed).
    private(set) var denied = false

    /// Every computer seen with either switch on.
    var macs: [String] { Array(Set(screenSharing).union(remoteLogin)).sorted() }

    @ObservationIgnored private var browsers: [NWBrowser] = []

    func start() {
        guard browsers.isEmpty else { return }
        browsers = [
            browse("_rfb._tcp") { [weak self] in self?.screenSharing = $0.sorted() },
            browse("_ssh._tcp") { [weak self] in self?.remoteLogin = Set($0) },
        ]
    }

    func stop() {
        browsers.forEach { $0.cancel() }
        browsers = []
    }

    private func browse(_ type: String, found: @escaping @MainActor ([String]) -> Void) -> NWBrowser {
        let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { results, _ in
            let names = Set(results.compactMap { result -> String? in
                if case let .service(name, _, _, _) = result.endpoint { return name }
                return nil
            })
            Task { @MainActor in found(Array(names)) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .waiting, .failed: self?.denied = true
                case .ready: self?.denied = false
                default: break
                }
            }
        }
        browser.start(queue: .main)
        return browser
    }
}
