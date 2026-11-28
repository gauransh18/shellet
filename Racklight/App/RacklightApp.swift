import SwiftUI

@main
struct RacklightApp: App {
    @State private var session = VNCSession()
    @State private var store = MachineStore()
    @State private var browser = BonjourBrowser()

    init() {
        // Crisp: Racklight is a work tool you reach for many times a day. One word to change.
        Feel.tone = .crisp
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session, store: store, browser: browser)
        }
    }
}

struct RootView: View {
    let session: VNCSession
    let store: MachineStore
    let browser: BonjourBrowser

    @AppStorage(Skin.storageKey) private var skin: Skin = .default
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if isRemote {
                // Deeper: the remote screen comes in from the trailing side, a short travel
                // with a fade; going back is the mirror.
                RemoteView(session: session)
                    .transition(pageTransition(from: .trailing))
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
        // The connecting card leaves quicker than things arrive.
        .animation(reduceMotion ? Feel.reduced : Feel.exit, value: session.phase == .connected)
        .sensoryFeedback(.success, trigger: session.phase) { _, new in new == .connected }
        .sensoryFeedback(.error, trigger: session.lastError) { _, new in new != nil }
        .onChange(of: session.phase) { _, phase in
            if phase == .connected, let id = session.machineID {
                store.markConnected(id)
            }
        }
    }

    private var isRemote: Bool {
        session.phase == .connecting || session.phase == .connected
    }

    private func pageTransition(from edge: HorizontalEdge) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .opacity.combined(with: .offset(x: edge == .trailing ? 32 : -32))
    }
}
