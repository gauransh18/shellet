import SwiftUI

/// Settings › Appearance: pick a look. Each option is previewed with that skin's
/// real tiles on its real background, so what you see is what you get.
struct AppearanceSettings: View {
    @AppStorage(Skin.storageKey) private var selection: Skin = .default
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Changes the home screen, the add and sign-in sheets, and the controls over a remote screen.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    ForEach(Skin.allCases) { skin in
                        SkinOption(skin: skin, isSelected: skin == selection) {
                            selection = skin
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Appearance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sensoryFeedback(.selection, trigger: selection)
        }
        // A presented sheet doesn't pick up the root's colour scheme when it changes
        // underneath it, so follow the selection here directly.
        .preferredColorScheme(selection.colorScheme)
        .tint(selection.tint)
        .animation(Feel.swap, value: selection)
    }
}

/// One look: a live preview on top, name and one line about it underneath.
private struct SkinOption: View {
    let skin: Skin
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 0) {
                SkinPreview(skin: skin)
                    .frame(height: 196)
                    .clipped()

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(skin.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(skin.summary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                        .contentTransition(.symbolEffect(.replace))
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground))
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            // The whole card, preview included, selects the look.
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator),
                                  lineWidth: isSelected ? 2.5 : 1)
            }
            .animation(Feel.pop, value: isSelected)
        }
        .buttonStyle(FeelPress(size: .large))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(skin.name). \(skin.summary)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Two sample machines, one up and one down, drawn by the skin itself.
private struct SkinPreview: View {
    let skin: Skin

    private static let studio = Machine(name: "Studio Mac mini", host: "studio.local", kind: .mac, model: "Mac16,10")
    private static let pihole = Machine(name: "Pi-hole", host: "10.0.1.20", kind: .raspberryPi)

    var body: some View {
        ZStack {
            skin.backdrop()
            HStack(spacing: skin == .console ? 0 : 10) {
                skin.sampleTile(Self.studio, unit: "U-01", status: .online(latencyMs: 12))
                skin.sampleTile(Self.pihole, unit: "U-02", status: .offline)
            }
            .padding(14)
        }
        // Each preview keeps its own light or dark look, whatever the sheet uses.
        .environment(\.colorScheme, skin.colorScheme)
        .environment(\.skin, skin)
    }
}
