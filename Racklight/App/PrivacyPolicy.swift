import SwiftUI

/// Shellet's privacy policy, shown in the app so it's there with or without a network.
/// Keep it in step with PRIVACY.md in the repository.
struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Shellet collects nothing about you. There is no account, no analytics, no advertising and no server of ours that your data passes through.")
                        .font(.body.weight(.semibold))
                    item("Your computers", "The names, addresses and settings of the computers you add are stored on this device only.")
                    item("Passwords", "Saved passwords stay in this device's Keychain, protected by Face ID. They are sent only to the computer they belong to, when you connect.")
                    item("Connections", "Shellet connects straight from this device to your computers, over your own network or your own Tailscale network. Nothing is relayed through us.")
                    item("Purchases", "Shellet Pro is bought through Apple. Apple handles the payment; Shellet only learns whether your Apple Account owns Pro.")
                    item("Shellet Tools", "The optional helper runs on your Mac and talks only to the Shellet app that installed it.")
                    Text("Last updated 4 December 2026.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Privacy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func item(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary)
        }
    }
}
