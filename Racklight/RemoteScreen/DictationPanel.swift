import SwiftUI
import UIKit

/// The card that rises over the keys while dictating: what was heard (editable),
/// a mic to pause or keep going, and the buttons that type it on the Mac.
struct DictationPanel: View {
    @Bindable var dictation: Dictation
    /// Types the text; `pressReturn` also presses Return after it.
    let onSend: (_ pressReturn: Bool) -> Void
    let onClose: () -> Void

    @Environment(\.skin) private var skin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var editing: Bool

    private var hasText: Bool {
        !dictation.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let p = skin.palette
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                meter(p)
                Text(status)
                    .font(p.labelFont)
                    .textCase(p.uppercaseLabels ? .uppercase : nil)
                    .foregroundStyle(p.secondary)
                    .contentTransition(.opacity)
                Spacer(minLength: 0)
                Button {
                    Haptics.choice()
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel("Close dictation")
            }

            TextField(placeholder, text: $dictation.text, axis: .vertical)
                .lineLimit(1...5)
                .font(.body)
                .foregroundStyle(p.text)
                .tint(p.accent)
                .focused($editing)
                .textInputAutocapitalization(.sentences)
                .accessibilityLabel("Dictated text")

            if case .unavailable(let message) = dictation.phase {
                VStack(alignment: .leading, spacing: 8) {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(p.danger)
                        .fixedSize(horizontal: false, vertical: true)
                    if message.contains("Settings"), let url = URL(string: UIApplication.openSettingsURLString) {
                        Button("Open Settings") { UIApplication.shared.open(url) }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    Haptics.choice()
                    if dictation.isListening {
                        dictation.stop()
                    } else {
                        editing = false
                        Task { await dictation.start() }
                    }
                } label: {
                    Label(dictation.isListening ? "Pause" : (hasText ? "Keep talking" : "Talk"),
                          systemImage: dictation.isListening ? "pause.fill" : "mic.fill")
                        .labelStyle(.titleAndIcon)
                }

                Spacer(minLength: 0)

                Button {
                    onSend(true)
                } label: {
                    Image(systemName: "return")
                }
                .accessibilityLabel("Type and press Return")
                .disabled(!hasText)

                Button {
                    onSend(false)
                } label: {
                    Label("Type", systemImage: "arrow.up")
                        .labelStyle(.titleAndIcon)
                }
                .accessibilityLabel("Type on the Mac")
                .disabled(!hasText)
            }
        }
        .buttonStyle(SkinKeyStyle(skin: skin))
        .padding(14)
        .paletteCard(p)
        .onChange(of: editing) { _, now in
            // Fixing a word by hand: stop listening so it doesn't type over the edit.
            if now { dictation.stop() }
        }
        .onTapGesture {} // keeps taps on the card from reaching the screen behind
    }

    private var status: String {
        switch dictation.phase {
        case .idle, .stopped: hasText ? "Check it, then type" : "Paused"
        case .starting: "Starting…"
        case .listening: "Listening"
        case .unavailable: "Can't listen"
        }
    }

    private var placeholder: String {
        dictation.isListening ? "Say what to type…" : "Text to type on the Mac"
    }

    /// A mic that swells with your voice while listening.
    private func meter(_ p: SkinPalette) -> some View {
        let listening = dictation.phase == .listening
        let level = CGFloat(dictation.level)
        return ZStack {
            Circle()
                .fill(p.accent.opacity(listening ? 0.25 : 0))
                .scaleEffect(reduceMotion ? 1 : 1 + level * 0.7)
                .opacity(reduceMotion ? Double(0.3 + level * 0.7) : 1)
            Image(systemName: listening ? "mic.fill" : "mic")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(listening ? p.accent : p.secondary)
        }
        .frame(width: 26, height: 26)
        .animation(.easeOut(duration: 0.08), value: level)
        .accessibilityHidden(true)
    }
}
