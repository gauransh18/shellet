import SwiftUI

@main
struct RacklightApp: App {
    @State private var session = VNCSession()
    @State private var store = MachineStore()
    @State private var browser = BonjourBrowser()
    @State private var pro = ProStore()

    init() {
        // Crisp: Racklight is a work tool you reach for many times a day. One word to change.
        Feel.tone = .crisp
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session, store: store, browser: browser)
                .environment(pro)
        }
    }
}

struct RootView: View {
    let session: VNCSession
    let store: MachineStore
    let browser: BonjourBrowser

    @AppStorage(Skin.storageKey) private var chosenSkin: Skin = .default
    @Environment(ProStore.self) private var pro
    @AppStorage(Preferences.seenTutorial) private var seenTutorial = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// Once per launch, over the app (which loads underneath, so it costs no time).
    @State private var showSplash = !SplashView.isDisabled

    /// Every look but the default is part of Shellet Pro. A choice made while Pro was
    /// active is kept, and comes back if Pro does.
    private var skin: Skin { pro.isPro ? chosenSkin : .default }

    var body: some View {
        content
            .onChange(of: pro.isPro, initial: true) { _, isPro in store.allowsAway = isPro }
            // Leaving the app closes the session cleanly; coming back resumes it after
            // Face ID, instead of finding the connection cut and showing an error.
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background: session.pause()
                case .active: Task { await session.resume() }
                default: break
                }
            }
            .overlay {
                if showSplash {
                    SplashView { showSplash = false }
                }
            }
    }

    private var content: some View {
        Group {
            if isRemote {
                // Deeper: the remote screen comes in from the trailing side, a short travel
                // with a fade; going back is the mirror.
                RemoteView(session: session, store: store)
                    .transition(pageTransition(from: .trailing))
            } else if !seenTutorial {
                // First launch: what to turn on on the Mac, before the machine list
                // starts looking (and iOS asks about the local network).
                TutorialView(mode: .firstLaunch) { seenTutorial = true }
                    .transition(.opacity)
            } else {
                MachineListView(session: session, store: store, browser: browser)
                    .transition(pageTransition(from: .leading))
            }
        }
        .environment(\.skin, skin)
        .preferredColorScheme(skin.colorScheme)
        .tint(skin.tint)
        // A new look is the same place with other content: a crossfade.
        .animation(reduceMotion ? Feel.reduced : Feel.swap, value: skin)
        .animation(reduceMotion ? Feel.reduced : Feel.panel, value: isRemote)
        .animation(reduceMotion ? Feel.reduced : Feel.panel, value: seenTutorial)
        // The connecting card leaves quicker than things arrive.
        .animation(reduceMotion ? Feel.reduced : Feel.exit, value: session.phase == .connected)
        .onChange(of: session.phase) { old, phase in
            if phase == .connected, let id = session.machineID {
                store.markConnected(id)
                Haptics.success()
            }
            // Leaving on purpose (no error) is a soft close.
            if case .disconnected(nil) = phase, old == .connected { Haptics.open() }
        }
        .onChange(of: session.lastError) { _, message in
            if message != nil { Haptics.error() }
        }
    }

    private var isRemote: Bool {
        session.phase == .connecting || session.phase == .connected || session.phase == .paused
    }

    private func pageTransition(from edge: HorizontalEdge) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .opacity.combined(with: .offset(x: edge == .trailing ? 32 : -32))
    }
}
