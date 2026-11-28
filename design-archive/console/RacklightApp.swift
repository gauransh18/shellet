import SwiftUI

@main
struct RacklightApp: App {
    @State private var session = VNCSession()
    @State private var store = MachineStore()
    @State private var browser = BonjourBrowser()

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

    var body: some View {
        Group {
            switch session.phase {
            case .connecting, .connected:
                RemoteView(session: session)
            case .idle, .disconnected:
                MachineListView(session: session, store: store, browser: browser)
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.phosphor)
        .animation(Theme.snap, value: session.phase == .connected)
        .sensoryFeedback(.success, trigger: session.phase) { _, new in new == .connected }
        .sensoryFeedback(.error, trigger: session.lastError) { _, new in new != nil }
        .onChange(of: session.phase) { _, phase in
            if phase == .connected, let id = session.machineID {
                store.markConnected(id)
            }
        }
    }
}
