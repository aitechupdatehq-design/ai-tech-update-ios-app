import Foundation
import Combine
import StoreKit

// MARK: - Membership (StoreKit 2)

/// AI Tech Update Plus — the app's supporter subscription, sold through
/// Apple's In-App Purchase (the only route Apple allows for subscriptions
/// in an app). Two products in ONE subscription group, created in App
/// Store Connect: monthly (com.aitechupdate.app.plus.monthly, live
/// since 3.0) and annual (com.aitechupdate.app.plus.annual, added in
/// 3.3 — see plus-package/PLUS-PACKAGE.md for its ASC setup). Same
/// group matters: moving between the two is a plan change handled by
/// Apple, not a second subscription. This store loads both products,
/// tracks whether the supporter entitlement is active (either product
/// counts), and handles buying and restoring.
@MainActor
final class MembershipStore: ObservableObject {
    static let monthlyProductID = "com.aitechupdate.app.plus.monthly"
    static let annualProductID = "com.aitechupdate.app.plus.annual"
    static let allProductIDs = [monthlyProductID, annualProductID]
    static let supporterProductIDs: Set<String> = [monthlyProductID, annualProductID]

    /// UserDefaults key PushRegistrar reads when registering the
    /// device token: true while this device's owner is a supporter,
    /// which is what puts the token in the backend's instant-alert
    /// tier (3.3, scope item 4). Written here, in refreshEntitlement,
    /// because this store is the one place that knows the truth.
    static let plusInstantAlertsKey = "plusInstantAlerts"

    @Published private(set) var monthlyProduct: Product?
    @Published private(set) var annualProduct: Product?
    @Published private(set) var isSupporter = false
    @Published private(set) var isWorking = false
    @Published var message: String?

    /// The monthly product, under the name the pre-3.3 screens used.
    /// Kept so any surface still asking for "the product" gets the
    /// monthly plan rather than nothing.
    var product: Product? { monthlyProduct }

    private var updatesTask: Task<Void, Never>?

    init() {
        updatesTask = listenForTransactions()
        Task {
            await loadProduct()
            await refreshEntitlement()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    func loadProduct() async {
        do {
            let products = try await Product.products(for: Self.allProductIDs)
            monthlyProduct = products.first { $0.id == Self.monthlyProductID }
            annualProduct = products.first { $0.id == Self.annualProductID }
        } catch {
            monthlyProduct = nil
            annualProduct = nil
        }
    }

    /// The monthly plan's introductory offer, when App Store Connect
    /// has one. The 3.3 free trial lives here once Andrew creates it
    /// (PLUS-PACKAGE.md); until then this is nil and the Plus screen
    /// shows no trial wording.
    var monthlyIntroductoryOffer: Product.SubscriptionOffer? {
        monthlyProduct?.subscription?.introductoryOffer
    }

    /// True only when the monthly plan really carries a free-trial
    /// introductory offer right now — the screen's trial lines key off
    /// this (and the remote-config switch), never off copy alone.
    var hasMonthlyFreeTrial: Bool {
        monthlyIntroductoryOffer?.paymentMode == .freeTrial
    }

    /// The entitlement is whatever Apple's current-entitlements stream
    /// says — never a local flag that could drift from reality. Either
    /// Plus product (monthly or annual) counts.
    func refreshEntitlement() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               Self.supporterProductIDs.contains(transaction.productID),
               transaction.revocationDate == nil {
                active = true
            }
        }
        isSupporter = active
        // 3.3 (item 4): the push tier follows the entitlement. When it
        // flips, re-register the token so the backend moves this
        // device between the standard and instant topic-alert tiers.
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: Self.plusInstantAlertsKey) != active {
            defaults.set(active, forKey: Self.plusInstantAlertsKey)
            PushRegistrar.registerCurrentToken()
        }
    }

    /// Buys whichever plan the user tapped (monthly or annual).
    func purchase(_ product: Product) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refreshEntitlement()
                    message = "Thank you — you're now a supporter."
                } else {
                    message = "Apple couldn't verify that purchase. If you were charged, tap Restore Purchases."
                }
            case .userCancelled:
                break
            case .pending:
                message = "Your purchase is pending approval. It will activate here once Apple confirms it."
            @unknown default:
                break
            }
        } catch {
            message = "The purchase didn't go through. Nothing was charged — you can try again."
        }
    }

    /// The pre-3.3 entry point: buys the monthly plan.
    func purchase() async {
        guard let monthlyProduct else { return }
        await purchase(monthlyProduct)
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        try? await AppStore.sync()
        await refreshEntitlement()
        message = isSupporter ? "Your membership is active — thank you." : "No active membership was found for your Apple ID."
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refreshEntitlement()
            }
        }
    }
}
