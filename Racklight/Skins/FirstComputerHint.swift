import SwiftUI

/// Nothing saved yet, but computers have turned up nearby: says what to do next, above
/// the Nearby list, in the current look.
struct FirstComputerHint: View {
    @Environment(\.skin) private var skin

    var body: some View {
        let p = skin.palette
        HStack(alignment: .center, spacing: 14) {
            Mascot(pose: .wave, size: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text("Add your first computer")
                    .font(p.labelFont)
                    .textCase(p.uppercaseLabels ? .uppercase : nil)
                    .foregroundStyle(p.text)
                Text("Tap Add next to it below, then tap it to connect.")
                    .font(.subheadline)
                    .foregroundStyle(p.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paletteCard(p)
        .accessibilityElement(children: .combine)
    }
}
