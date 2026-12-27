import StoreKit
import SwiftUI

/// Trendy+, the paid version: a feed without advertisements. There is nothing to turn on here. It shows in the settings as
/// soon as App Store Connect offers a subscription with this name, and Apple keeps the record of who has paid.
@MainActor
final class TrendyPlus: ObservableObject {
    static let shared = TrendyPlus()
    static let products = ["pl.rauls.plus.month"]
    /// There is something to buy.
    @Published private(set) var offered = false
    @Published private(set) var active = false
    private var updates: Task<Void, Never>?

    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await change in Transaction.updates {
                if case .verified(let paid) = change { await paid.finish() }
                await self?.refresh()
            }
        }
        Task {
            await refresh()
            offered = (try? await Product.products(for: Self.products))?.isEmpty == false
        }
    }

    func refresh() async {
        var paid = false
        for await entry in Transaction.currentEntitlements {
            if case .verified(let bought) = entry, Self.products.contains(bought.productID), bought.revocationDate == nil { paid = true }
        }
        active = paid
    }
}

/// What Trendy+ gives. The price, the period, buying and restoring are Apple's own part of the page.
struct PlusPage: View {
    @ObservedObject private var plus = TrendyPlus.shared

    var body: some View {
        SubscriptionStoreView(productIDs: TrendyPlus.products) {
            VStack(spacing: 16) {
                HStack(alignment: .top, spacing: 4) {
                    Wordmark().frame(width: 150, height: 38)
                    Image(systemName: "plus").font(.system(size: 20, weight: .black)).foregroundStyle(Color.brand)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: "Trendy+"))
                if plus.active {
                    Label("Masz Trendy+", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Color.brand)
                }
                Text("Feed bez reklam. Wspierasz też rozwój Trendy.")
                    .foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
            }
            .foregroundStyle(Color.textPrimary)
            .padding(24)
        }
        .subscriptionStoreControlStyle(.prominentPicker)
        .storeButton(.visible, for: .restorePurchases)
        .storeButton(.hidden, for: .cancellation)
        .subscriptionStorePolicyDestination(url: URL(string: "https://whostrendy.com/privacy.html")!, for: .privacyPolicy)
        .subscriptionStorePolicyDestination(url: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!, for: .termsOfService)
        .tint(Color.brand)
        .background(Color.canvas.ignoresSafeArea())
        .onInAppPurchaseCompletion { _, _ in await plus.refresh() }
    }
}
