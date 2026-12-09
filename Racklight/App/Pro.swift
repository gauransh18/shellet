import StoreKit
import SwiftUI
import Observation

/// Shellet Pro: more than one computer, away-from-home access, the dashboard and every
/// look. Sold in the App Store build only. Shellet is open source, and a copy built from
/// the source (any Debug build, or a Release build under another bundle ID) has every
/// feature, with no flag to set.
///
/// Debug builds: `-rlStore YES` acts like the App Store build (features locked),
/// `-rlMockStore YES` adds made-up plans and a pretend purchase for testing the paywall
/// outside Xcode's StoreKit testing.
@MainActor
@Observable
final class ProStore {
    nonisolated static let yearlyID = "app.racklight.pro.yearly"
    nonisolated static let lifetimeID = "app.racklight.pro.lifetime"
    nonisolated static let productIDs = [yearlyID, lifetimeID]
    static let officialBundleID = "app.racklight.spike"

    /// The plans as they're shown, yearly first.
    private(set) var plans: [ProPlan] = []
    private(set) var isLoading = false
    private(set) var loadFailed = false
    /// What this Apple Account owns right now, if anything.
    private(set) var owned: Ownership?

    @ObservationIgnored private var updates: Task<Void, Never>?

    enum Ownership: Equatable {
        case yearly(renews: Date?, willRenew: Bool)
        case lifetime
    }

    init() {
        guard Self.sellsPro else { return }
        // Renewals, refunds and purchases made on another device arrive here.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    /// Whether this build sells Pro at all.
    static var sellsPro: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "rlStore")
        #else
        Bundle.main.bundleIdentifier == officialBundleID
        #endif
    }

    /// Whether the Pro features are on.
    var isPro: Bool { !Self.sellsPro || owned != nil }

    // MARK: Loading

    func load() async {
        guard Self.sellsPro, plans.isEmpty, !isLoading else { return }
        isLoading = true
        loadFailed = false
        defer { isLoading = false }
        #if DEBUG
        if Self.mock {
            plans = [ProPlan.mockYearly, ProPlan.mockLifetime]
            return
        }
        #endif
        do {
            let found = try await Product.products(for: Self.productIDs)
            plans = Self.productIDs.compactMap { id in found.first { $0.id == id } }.map(ProPlan.init)
            loadFailed = plans.isEmpty
        } catch {
            loadFailed = true
        }
    }

    /// Reads what the account owns from StoreKit.
    func refresh() async {
        guard Self.sellsPro else { return }
        #if DEBUG
        if Self.mock { return }
        #endif
        var found: Ownership?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            switch transaction.productID {
            case Self.lifetimeID:
                found = .lifetime
            case Self.yearlyID where found != .lifetime:
                let status = await transaction.subscriptionStatus
                var willRenew = true
                if case .verified(let info)? = status?.renewalInfo { willRenew = info.willAutoRenew }
                found = .yearly(renews: transaction.expirationDate, willRenew: willRenew)
            default:
                break
            }
        }
        owned = found
    }

    // MARK: Buying

    /// Takes the result of the view's purchase action. True when Pro is now on.
    func handle(_ result: Product.PurchaseResult) async -> Bool {
        guard case .success(.verified(let transaction)) = result else { return false }
        await transaction.finish()
        await refresh()
        return isPro
    }

    /// Only ever from the person pressing Restore Purchases.
    func restore() async {
        #if DEBUG
        if Self.mock { return }
        #endif
        try? await AppStore.sync()
        await refresh()
    }

    #if DEBUG
    static var mock: Bool { UserDefaults.standard.bool(forKey: "rlMockStore") }

    func mockPurchase(_ plan: ProPlan) async -> Bool {
        try? await Task.sleep(for: .milliseconds(600))
        owned = plan.kind == .lifetime ? .lifetime : .yearly(renews: .now.addingTimeInterval(365 * 86_400), willRenew: true)
        return true
    }
    #endif
}

/// One plan on the paywall, with every word about its price taken from StoreKit.
struct ProPlan: Identifiable {
    enum Kind { case yearly, lifetime }

    let id: String
    let kind: Kind
    /// "$19.99", in the buyer's own currency.
    let price: String
    /// "per year" or "once".
    let period: String
    /// "$1.67/month", yearly only, and always shown smaller than the price.
    let perMonth: String?
    let product: Product?

    var name: String { kind == .yearly ? "Yearly" : "Lifetime" }

    /// The legal line under the button.
    var terms: String {
        kind == .yearly ? "\(price)/year. Auto-renews. Cancel anytime." : "One payment of \(price). No renewal."
    }

    var buttonTitle: String { kind == .yearly ? "Subscribe yearly" : "Buy lifetime" }

    init(_ product: Product) {
        self.id = product.id
        self.product = product
        self.price = product.displayPrice
        if let period = product.subscription?.subscriptionPeriod {
            kind = .yearly
            self.period = period.unit == .year && period.value == 1 ? "per year" : "per \(period.value) \(period.unit)"
            if period.unit == .year {
                perMonth = (product.price / Decimal(12 * period.value)).formatted(product.priceFormatStyle) + "/month"
            } else {
                perMonth = nil
            }
        } else {
            kind = .lifetime
            period = "once"
            perMonth = nil
        }
    }

    #if DEBUG
    private init(id: String, kind: Kind, price: String, period: String, perMonth: String?) {
        self.id = id
        self.kind = kind
        self.price = price
        self.period = period
        self.perMonth = perMonth
        self.product = nil
    }

    static let mockYearly = ProPlan(id: ProStore.yearlyID, kind: .yearly, price: "$19.99", period: "per year", perMonth: "$1.67/month")
    static let mockLifetime = ProPlan(id: ProStore.lifetimeID, kind: .lifetime, price: "$49.99", period: "once", perMonth: nil)
    #endif
}

/// What someone reached for when the paywall opened: it leads the paywall.
enum ProFeature: String, Identifiable {
    case all, computers, away, dashboard, looks

    var id: String { rawValue }
}
