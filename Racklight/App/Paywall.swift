import StoreKit
import SwiftUI

/// Opens the paywall, led by what the person just reached for.
struct ProRequest: Identifiable {
    let id = UUID()
    let feature: ProFeature
    /// The computer in view, drawn in the hero with its real name and status.
    var machine: Machine?
    var online: Bool?
}

extension View {
    /// Shows the Shellet Pro paywall as a sheet sized to its content.
    func proPaywall(_ request: Binding<ProRequest?>) -> some View {
        sheet(item: request) { request in
            ProPaywall(request: request)
        }
    }
}

/// The Shellet Pro paywall. It leads with the feature they tapped and their own
/// computer, then says what else Pro includes, the two plans, the button and the
/// legal line. Prices, periods and currency all come from StoreKit.
struct ProPaywall: View {
    let request: ProRequest

    @Environment(ProStore.self) private var pro
    @Environment(\.skin) private var skin
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @State private var selectedID = ProStore.yearlyID
    @State private var working = false
    @State private var problem: String?
    @State private var height: CGFloat = 640
    @State private var showingPrivacy = false

    var body: some View {
        let p = skin.palette
        content(p)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background(p.background.ignoresSafeArea())
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(skin.sheetCornerRadius)
            .preferredColorScheme(skin.colorScheme)
            .task { await pro.load() }
            .sheet(isPresented: $showingPrivacy) { PrivacyPolicyView() }
            .onChange(of: pro.isPro) { _, isPro in if isPro { dismiss() } }
            .alert("Couldn't complete the purchase", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") { problem = nil }
            } message: {
                Text(problem ?? "")
            }
    }

    private func content(_ p: SkinPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text("Shellet Pro")
                    .font(.system(.caption, design: .monospaced).weight(.bold))
                    .tracking(2)
                    .textCase(.uppercase)
                    .foregroundStyle(p.secondary)
                    .padding(.top, 14)
                Spacer()
                closeButton(p)
            }

            ProHero(request: request, palette: p)
                .padding(.top, 2)
                .padding(.bottom, 18)

            Text(headline)
                .font(p.titleFont)
                .textCase(p.uppercaseLabels ? .uppercase : nil)
                .foregroundStyle(p.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(alsoIncludes)
                .font(.subheadline)
                .foregroundStyle(p.secondary)
                .padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)

            plans(p)
                .padding(.top, 16)

            buyButton(p)
                .padding(.top, 12)

            Text(selectedPlan?.terms ?? " ")
                .font(.footnote)
                .foregroundStyle(p.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
                .redacted(reason: selectedPlan == nil ? .placeholder : [])

            links(p)
        }
    }

    // MARK: Words

    private var headline: String {
        switch request.feature {
        case .all: "Every Mac, from anywhere"
        case .computers: "Add every computer"
        case .away: "Reach it from anywhere"
        case .dashboard: "Power, sound and brightness"
        case .looks: "Use all six looks"
        }
    }

    private var alsoIncludes: String {
        switch request.feature {
        case .all: "Every computer, away access, the dashboard and every look."
        case .computers: "Plus away access, the dashboard and every look."
        case .away: "Plus every computer, the dashboard and every look."
        case .dashboard: "Plus every computer, away access and every look."
        case .looks: "Plus every computer, away access and the dashboard."
        }
    }

    // MARK: Plans

    private var selectedPlan: ProPlan? { pro.plans.first { $0.id == selectedID } }

    @ViewBuilder
    private func plans(_ p: SkinPalette) -> some View {
        if pro.loadFailed {
            VStack(alignment: .leading, spacing: 8) {
                Text("Couldn't load the prices. Check your connection.")
                    .font(.subheadline)
                    .foregroundStyle(p.text)
                Button("Try again") { Task { await pro.load() } }
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .paletteCard(p)
        } else {
            HStack(spacing: 10) {
                if pro.plans.isEmpty {
                    // Prices on their way: the layout with the figures hidden, never a made-up price.
                    PlanCard(name: "Yearly", price: "$00.00", period: "per year", selected: true, palette: p)
                        .redacted(reason: .placeholder)
                    PlanCard(name: "Lifetime", price: "$00.00", period: "once", selected: false, palette: p)
                        .redacted(reason: .placeholder)
                } else {
                    ForEach(pro.plans) { plan in
                        Button {
                            Haptics.choice()
                            selectedID = plan.id
                        } label: {
                            PlanCard(name: plan.name, price: plan.price, period: plan.period,
                                     selected: plan.id == selectedID, palette: p)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(plan.id == selectedID ? [.isSelected] : [])
                        .accessibilityLabel("\(plan.name), \(plan.price) \(plan.period)")
                    }
                }
            }
        }
    }

    private func buyButton(_ p: SkinPalette) -> some View {
        Button {
            Task { await buy() }
        } label: {
            ZStack {
                Text(selectedPlan?.buttonTitle ?? "Subscribe yearly")
                    .opacity(working ? 0 : 1)
                if working { ProgressView().tint(p.onAccent) }
            }
            .font(.headline.weight(.heavy))
            .tracking(p.uppercaseLabels ? 1.4 : 0)
            .textCase(p.uppercaseLabels ? .uppercase : nil)
            .foregroundStyle(p.onAccent)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(p.accent, in: RoundedRectangle(cornerRadius: p.radius == 0 ? 0 : 14, style: .continuous))
        }
        .buttonStyle(FeelPress())
        .disabled(selectedPlan == nil || working)
    }

    private func links(_ p: SkinPalette) -> some View {
        HStack(spacing: 18) {
            Button("Restore Purchases") {
                Task {
                    await pro.restore()
                    if !pro.isPro { problem = "No Shellet Pro purchase was found for this Apple Account." }
                }
            }
            Link("Terms of Use", destination: Links.terms)
            Button("Privacy Policy") { showingPrivacy = true }
        }
        .font(.footnote)
        .foregroundStyle(p.secondary)
        .tint(p.secondary)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    private func closeButton(_ p: SkinPalette) -> some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(p.text)
                .frame(width: 32, height: 32)
                .background(Circle().fill(p.surface))
                .overlay(Circle().strokeBorder(p.secondary, lineWidth: 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }

    // MARK: Buying

    private func buy() async {
        guard let plan = selectedPlan else { return }
        working = true
        defer { working = false }
        #if DEBUG
        if ProStore.mock {
            if await pro.mockPurchase(plan) { Haptics.success() }
            return
        }
        #endif
        guard let product = plan.product else { return }
        do {
            if await pro.handle(try await purchase(product)) { Haptics.success() }
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// One plan: its name, then the amount charged, the biggest price on the card.
private struct PlanCard: View {
    let name: String
    let price: String
    let period: String
    let selected: Bool
    let palette: SkinPalette

    var body: some View {
        let p = palette
        VStack(alignment: .leading, spacing: 9) {
            Text(name)
                .font(.system(.caption, design: .monospaced).weight(.bold))
                .tracking(1.6)
                .textCase(.uppercase)
                .foregroundStyle(p.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(price)
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(p.text)
                    .minimumScaleFactor(0.8)
                Text(period)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(p.text)
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(p.surface, in: RoundedRectangle(cornerRadius: min(p.radius, 14), style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: min(p.radius, 14), style: .continuous)
                .strokeBorder(selected ? p.text : p.stroke, lineWidth: selected ? 2 : 1)
        }
        .contentShape(Rectangle())
    }
}

/// The picture at the top: the feature they reached for, drawn with their own
/// computer where there is one, and the crab waving from its corner.
private struct ProHero: View {
    let request: ProRequest
    let palette: SkinPalette

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // The crab stands on the picture's top edge, clear of what's drawn in it.
            picture
                .padding(.top, 90)
            Mascot(pose: .wave, size: 92, arrives: false)
                .offset(x: -8, y: 0)
        }
    }

    @ViewBuilder
    private var picture: some View {
        switch request.feature {
        case .all, .computers: computers
        case .away: away
        case .dashboard: dashboard
        case .looks: looks
        }
    }

    private var p: SkinPalette { palette }
    private var corner: CGFloat { min(p.radius, 14) }

    /// Their computer, and room for more.
    private var computers: some View {
        HStack(spacing: 8) {
            machineTile
            emptyTile
            emptyTile
        }
    }

    /// Their computer, reached from the road.
    private var away: some View {
        HStack(spacing: 10) {
            VStack(spacing: 6) {
                Image(systemName: "iphone")
                    .font(.system(size: 30, weight: .regular))
                Text("Anywhere")
                    .font(.system(.caption2, design: .monospaced).weight(.bold))
                    .textCase(.uppercase)
            }
            .foregroundStyle(p.text)
            .frame(width: 76)
            Line()
                .stroke(p.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                .frame(height: 1)
            machineTile
                .frame(maxWidth: 170)
        }
    }

    /// The dashboard's controls, for their computer.
    private var dashboard: some View {
        VStack(spacing: 8) {
            controlRow(symbol: "speaker.wave.2.fill", label: "Volume", level: 0.6)
            controlRow(symbol: "sun.max.fill", label: "Brightness", level: 0.8)
            HStack(spacing: 8) {
                chip(symbol: "moon.fill", label: "Sleep")
                chip(symbol: "arrow.clockwise", label: "Restart")
            }
        }
    }

    /// Every look, side by side.
    private var looks: some View {
        HStack(spacing: 6) {
            ForEach(Skin.allCases) { skin in
                let s = skin.palette
                VStack(alignment: .leading, spacing: 5) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(s.accent)
                        .frame(width: 18, height: 6)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(s.text.opacity(0.85))
                        .frame(height: 4)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(s.secondary.opacity(0.7))
                        .frame(width: 22, height: 4)
                }
                .padding(8)
                .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                .background(s.background, in: RoundedRectangle(cornerRadius: min(s.radius, 10)))
                .overlay(RoundedRectangle(cornerRadius: min(s.radius, 10)).strokeBorder(s.stroke, lineWidth: 1))
                .accessibilityHidden(true)
            }
        }
    }

    // MARK: Parts

    private var machineTile: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: request.machine?.symbolName ?? "macmini")
                    .font(.system(size: 17))
                    .foregroundStyle(p.text)
                Spacer(minLength: 4)
                if let online = request.online {
                    Circle()
                        .fill(online ? Color.green : p.secondary)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel(online ? "Online" : "Offline")
                }
            }
            Text(request.machine?.name ?? "Your Mac")
                .font(.subheadline.weight(.heavy))
                .textCase(p.uppercaseLabels ? .uppercase : nil)
                .foregroundStyle(p.text)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .padding(11)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
        .background(p.surface, in: RoundedRectangle(cornerRadius: corner))
        .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(p.stroke, lineWidth: 1))
    }

    private var emptyTile: some View {
        Image(systemName: "plus")
            .font(.system(size: 22, weight: .light))
            .foregroundStyle(p.secondary)
            .frame(maxWidth: .infinity, minHeight: 82)
            .overlay(RoundedRectangle(cornerRadius: corner)
                .strokeBorder(p.stroke, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .accessibilityHidden(true)
    }

    private func controlRow(symbol: String, label: String, level: CGFloat) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .frame(width: 22)
            Text(label)
                .font(.subheadline.weight(.semibold))
                .frame(width: 88, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.stroke)
                    Capsule().fill(p.text).frame(width: geo.size.width * level)
                }
            }
            .frame(height: 5)
        }
        .foregroundStyle(p.text)
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(p.surface, in: RoundedRectangle(cornerRadius: corner))
        .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(p.stroke, lineWidth: 1))
    }

    private func chip(symbol: String, label: String) -> some View {
        Label(label, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(p.text)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(p.surface, in: RoundedRectangle(cornerRadius: corner))
            .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(p.stroke, lineWidth: 1))
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// In place of a Pro feature: what it is, and the way to it.
struct ProLockCard: View {
    let feature: ProFeature
    let palette: SkinPalette
    let open: () -> Void

    var body: some View {
        let p = palette
        Button(action: open) {
            HStack(alignment: .center, spacing: 12) {
                Mascot(pose: .hello, size: 44, arrives: false)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.heavy))
                        .textCase(p.uppercaseLabels ? .uppercase : nil)
                        .foregroundStyle(p.text)
                    Text("Part of Shellet Pro")
                        .font(.footnote)
                        .foregroundStyle(p.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(p.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .paletteCard(p)
            .contentShape(Rectangle())
        }
        .buttonStyle(FeelPress())
        .accessibilityHint("Shows Shellet Pro")
    }

    private var title: String {
        switch feature {
        case .all: "Shellet Pro"
        case .computers: "Add more computers"
        case .away: "Reach it from anywhere"
        case .dashboard: "Power, sound and brightness"
        case .looks: "Every look"
        }
    }
}

enum Links {
    /// Apple's standard licence agreement, which Shellet uses as its Terms of Use.
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
