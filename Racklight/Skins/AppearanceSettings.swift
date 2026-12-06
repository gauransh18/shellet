import SwiftUI

/// Config: everything you can tune, in one place. Theme, haptics, how the
/// trackpad and the screen behave.
struct AppearanceSettings: View {
    @AppStorage(Skin.storageKey) private var chosenSkin: Skin = .default
    @AppStorage(Haptics.enabledKey) private var hapticsOn = true
    @AppStorage(Preferences.pointerSpeed) private var pointerSpeed = 1.0
    @AppStorage(Preferences.naturalScrolling) private var naturalScrolling = true
    @AppStorage(Preferences.reactiveGrid) private var reactiveGrid = true
    @AppStorage(Preferences.padShowsScreen) private var padShowsScreen = false
    @AppStorage(Preferences.zoomLens) private var zoomLens = true
    @AppStorage(Preferences.lensMagnification) private var lensMagnification = 2.5
    @AppStorage(Preferences.followTyping) private var followTyping = true
    @Environment(\.dismiss) private var dismiss
    @Environment(ProStore.self) private var pro
    @State private var showingTutorial = false
    @State private var proRequest: ProRequest?
    @State private var managingSubscription = false
    @State private var restoring = false

    /// The look in use: without Shellet Pro, the default one.
    private var skin: Skin { pro.isPro ? chosenSkin : .default }

    var body: some View {
        NavigationStack {
            Form {
                if ProStore.sellsPro {
                    proSection
                }

                Section {
                    NavigationLink {
                        ThemePicker()
                    } label: {
                        LabeledContent {
                            Text(skin.name)
                        } label: {
                            Label("Theme", systemImage: "paintpalette")
                        }
                    }
                    Toggle(isOn: Binding(get: { hapticsOn }, set: { on in
                        hapticsOn = on
                        if on { Haptics.choice() }
                    })) {
                        Label("Haptics", systemImage: "waveform")
                    }
                } header: {
                    Text("Look & feel")
                } footer: {
                    Text("Haptics: clicks, scrolling, drags, screen edges and Mac gestures you can feel.")
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Pointer speed", systemImage: "cursorarrow.motionlines")
                        HStack(spacing: 10) {
                            Image(systemName: "tortoise").foregroundStyle(.secondary)
                            Slider(value: Binding(get: { pointerSpeed }, set: { new in
                                if (new * 10).rounded() != (pointerSpeed * 10).rounded() { Haptics.choice() }
                                pointerSpeed = new
                            }), in: 0.4...2.5)
                            .accessibilityLabel("Pointer speed")
                            .accessibilityValue(String(format: "%.1f times", pointerSpeed))
                            Image(systemName: "hare").foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    Toggle(isOn: $naturalScrolling) {
                        Label("Natural scrolling", systemImage: "arrow.up.and.down")
                    }
                    Toggle(isOn: $reactiveGrid) {
                        Label("Animated dot grid", systemImage: "circle.grid.3x3")
                    }
                    Toggle(isOn: $padShowsScreen) {
                        Label("Show screen above trackpad", systemImage: "rectangle.tophalf.inset.filled")
                    }
                } header: {
                    Text("Trackpad")
                } footer: {
                    Text("Natural scrolling: content moves with your fingers, like a Mac trackpad.")
                }

                Section {
                    Toggle(isOn: $zoomLens) {
                        Label("Zoom lens", systemImage: "magnifyingglass.circle")
                    }
                    if zoomLens {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Lens magnification \(lensMagnification, specifier: "%.1f")×")
                            Slider(value: $lensMagnification, in: 1.5...4, step: 0.5)
                                .accessibilityLabel("Lens magnification")
                        }
                        .padding(.vertical, 4)
                    }
                    Toggle(isOn: $followTyping) {
                        Label("Zoom to typing", systemImage: "character.cursor.ibeam")
                    }
                } header: {
                    Text("Screen")
                } footer: {
                    Text("The lens magnifies what's under the pointer while you move it on the screen. Zoom to typing follows the text you type while the keyboard is up.")
                }

                Section {
                    Button {
                        Haptics.open()
                        showingTutorial = true
                    } label: {
                        Label("How to use Shellet", systemImage: "questionmark.circle")
                    }
                } header: {
                    Text("Help")
                } footer: {
                    Text("What to turn on on your Mac, and how the pages, gestures and keys work.")
                }

                Section {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                }
            }
            .navigationTitle("Config")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: naturalScrolling) { _, _ in Haptics.choice() }
            .onChange(of: reactiveGrid) { _, _ in Haptics.choice() }
            .onChange(of: padShowsScreen) { _, _ in Haptics.choice() }
            .onChange(of: zoomLens) { _, _ in Haptics.choice() }
            .onChange(of: followTyping) { _, _ in Haptics.choice() }
            .onChange(of: lensMagnification) { _, _ in Haptics.choice() }
        }
        // A presented sheet doesn't pick up the root's colour scheme when it changes
        // underneath it, so follow the theme here directly.
        .preferredColorScheme(skin.colorScheme)
        .tint(skin.tint)
        .animation(Feel.swap, value: skin)
        .proPaywall($proRequest)
        .manageSubscriptionsSheet(isPresented: $managingSubscription)
        .fullScreenCover(isPresented: $showingTutorial) {
            TutorialView(mode: .revisit) { showingTutorial = false }
                .environment(\.skin, skin)
                .preferredColorScheme(skin.colorScheme)
                .tint(skin.tint)
        }
    }
}

extension AppearanceSettings {
    /// Shellet Pro: what this Apple Account has, or the way to it.
    @ViewBuilder
    var proSection: some View {
        Section {
            switch pro.owned {
            case .lifetime:
                LabeledContent {
                    Text("Lifetime")
                } label: {
                    Label("Shellet Pro", systemImage: "checkmark.seal")
                }
            case .yearly(let renews, let willRenew):
                LabeledContent {
                    if let renews {
                        Text("\(willRenew ? "Renews" : "Ends") \(renews.formatted(date: .abbreviated, time: .omitted))")
                    } else {
                        Text("Yearly")
                    }
                } label: {
                    Label("Shellet Pro", systemImage: "checkmark.seal")
                }
                Button("Manage Subscription") { managingSubscription = true }
            case nil:
                Button {
                    Haptics.open()
                    proRequest = ProRequest(feature: .all)
                } label: {
                    LabeledContent {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    } label: {
                        Label("Get Shellet Pro", systemImage: "sparkles")
                    }
                }
                Button {
                    Task {
                        restoring = true
                        await pro.restore()
                        restoring = false
                    }
                } label: {
                    HStack {
                        Text("Restore Purchases")
                        if restoring {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(restoring)
            }
        } footer: {
            if pro.owned == nil {
                Text("Every computer, away from home, the dashboard and every look.")
            }
        }
    }
}

/// Config › Theme: pick a look. Each option is previewed with that skin's real
/// tiles on its real background, so what you see is what you get.
struct ThemePicker: View {
    @AppStorage(Skin.storageKey) private var selection: Skin = .default
    @Environment(ProStore.self) private var pro
    @State private var proRequest: ProRequest?

    /// Without Shellet Pro, the default look is the one in use.
    private var inUse: Skin { pro.isPro ? selection : .default }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Changes the home screen, the sheets, and the controls in a session.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                ForEach(Skin.allCases) { skin in
                    let locked = !pro.isPro && skin != .default
                    SkinOption(skin: skin, isSelected: skin == inUse, isLocked: locked) {
                        if locked {
                            Haptics.open()
                            proRequest = ProRequest(feature: .looks)
                        } else {
                            selection = skin
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .proPaywall($proRequest)
        .navigationTitle("Theme")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selection) { _, _ in Haptics.isEnabled }
    }
}

/// One look: a live preview on top, name and one line about it underneath.
private struct SkinOption: View {
    let skin: Skin
    let isSelected: Bool
    var isLocked = false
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
                    if isLocked {
                        Text("Pro")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .overlay(Capsule().strokeBorder(.separator))
                    }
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
        .accessibilityLabel("\(skin.name). \(skin.summary)\(isLocked ? ". Part of Shellet Pro." : "")")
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
