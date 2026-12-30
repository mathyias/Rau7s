import FirebaseAuth
import FirebaseFirestore
import StoreKit
import SwiftUI

/// Trendy+, the paid version: a feed without advertisements, and the sign of a checked account for whoever passes the check. There is nothing to turn on here. It shows in the settings as
/// soon as App Store Connect offers a subscription with this name, and Apple keeps the record of who has paid.
@MainActor
final class TrendyPlus: ObservableObject {
    static let shared = TrendyPlus()
    static let products = ["pl.rauls.plus.month"]
    /// What there is to buy, with Apple's prices. Fetched when the app opens, so that the page has it at once.
    @Published private(set) var goods: [Product] = []
    var offered: Bool { !goods.isEmpty }
    @Published private(set) var active = false
    /// The sign can be asked for (config/verification, set in the back office).
    @Published private(set) var badges = false
    /// The account and the purchase the server has been told about.
    private var told: String?
    private var updates: Task<Void, Never>?

    func start() {
        Task {
            badges = (try? await Firestore.firestore().document("config/verification").getDocument())?.get("open") as? Bool ?? badges
            // Another account may have been opened since.
            if updates != nil { await refresh() }
        }
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await change in Transaction.updates {
                if case .verified(let paid) = change { await paid.finish() }
                await self?.refresh()
            }
        }
        Task {
            await refresh()
            await stock()
        }
    }

    /// False when Apple did not answer.
    @discardableResult func stock() async -> Bool {
        if goods.isEmpty { goods = (try? await Product.products(for: Self.products)) ?? [] }
        return offered
    }

    func refresh() async {
        var paid = false, receipt: String?
        for await entry in Transaction.currentEntitlements {
            if case .verified(let bought) = entry, Self.products.contains(bought.productID), bought.revocationDate == nil {
                paid = true
                receipt = entry.jwsRepresentation
            }
        }
        active = paid
        #if DEBUG
        if ScreenTour.screen == "plus-have" { active = true }
        #endif
        guard let receipt, let me = Auth.auth().currentUser?.uid, told != me + receipt else { return }
        if (try? await AccountServer.bought(receipt)) != nil { told = me + receipt }
    }
}

/// What Trendy+ gives. The price, the period, buying and restoring are Apple's own part of the page.
struct PlusPage: View {
    @ObservedObject private var plus = TrendyPlus.shared
    @State private var failed = false
    @State private var attempt = 0
    /// Between the tap and Apple's answer.
    @State private var buying = false
    @State private var managing = false

    var body: some View {
        Group {
            if plus.active { page { own } }
            else if plus.offered { store }
            else { page { waiting } }
        }
        .tint(Color.brand)
        .background(Color.canvas.ignoresSafeArea())
        .overlay {
            if buying {
                ZStack {
                    Color.canvas.opacity(0.7).ignoresSafeArea()
                    TrendyLoader(size: 46, glass: true)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: buying)
        .manageSubscriptionsSheet(isPresented: $managing)
        .onChange(of: managing) { _, open in if !open { Task { await plus.refresh() } } }
        .task(id: attempt) {
            failed = false
            await plus.refresh()
            #if DEBUG
            if ScreenTour.screen == "plus" { return }
            #endif
            let there = await plus.stock()
            if !Task.isCancelled { failed = !there }
        }
    }

    private var store: some View {
        SubscriptionStoreView(subscriptions: plus.goods) { gifts.padding(24) }
            .subscriptionStoreControlStyle(.prominentPicker)
            .storeButton(.visible, for: .restorePurchases)
            .storeButton(.hidden, for: .cancellation)
            .subscriptionStorePolicyDestination(url: URL(string: "https://whostrendy.com/privacy.html")!, for: .privacyPolicy)
            .subscriptionStorePolicyDestination(url: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!, for: .termsOfService)
            .onInAppPurchaseStart { _ in buying = true }
            .onInAppPurchaseCompletion { _, _ in
                await plus.refresh()
                buying = false
            }
    }

    private func page<Bottom: View>(@ViewBuilder _ bottom: () -> Bottom) -> some View {
        let below = bottom()
        return MiddlePage {
            VStack(spacing: 28) {
                gifts
                below
            }
        }
    }

    /// For whoever has it already: nothing to buy, only a way to change or stop it.
    private var own: some View {
        VStack(spacing: 10) {
            AccountButton(title: "Zarządzaj subskrypcją", look: .quiet) { managing = true }
            Text("Możesz ją zmienić albo anulować w każdej chwili.")
                .font(.footnote).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
        }
    }

    @ViewBuilder private var waiting: some View {
        if failed {
            VStack(spacing: 14) {
                Text("Nie udało się wczytać subskrypcji. Sprawdź internet.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                AccountButton(title: "Spróbuj ponownie", look: .quiet) { attempt += 1 }
            }
        } else {
            TrendyLoader(size: 46, glass: true).frame(maxWidth: .infinity, minHeight: 140)
        }
    }

    private var gifts: some View {
        VStack(spacing: 18) {
            HStack(alignment: .top, spacing: 4) {
                Wordmark().frame(width: 190, height: 48)
                Image(systemName: "plus").font(.system(size: 24, weight: .black)).foregroundStyle(Color.brand)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: "Trendy+"))
            if plus.active {
                Label("Masz Trendy+", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Color.brand)
            }
            PointList {
                PointRow(sign: "rectangle.slash", title: "Feed bez reklam", words: "Działa od razu po zakupie.")
                PointRow(sign: "square.and.arrow.down", title: "Zapis bez znaku", words: "Twoje posty i Dropy zapiszesz na telefonie bez znaku Trendy.")
                PointRow(sign: "checkmark.square", title: "Znaczek weryfikacji", words: "Poprosisz o niego w ustawieniach. Najpierw sprawdzamy, czy konto jest Twoje. Jeśli odmówimy, reszta Trendy+ działa dalej.")
            }
        }
        .foregroundStyle(Color.textPrimary)
    }
}

/// A page with little on it: it stands in the middle of the screen, and scrolls once the text is too large for it.
struct MiddlePage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content()
                    .frame(maxWidth: 420)
                    .padding(.horizontal, 20).padding(.vertical, 24)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// What something gives, point by point on one plate.
struct PointList<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 20) { content() }
            .padding(18)
            .frame(maxWidth: 420, alignment: .leading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct PointRow: View {
    let sign: String
    let title: LocalizedStringKey
    let words: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: sign).font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.brand).frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(Color.textPrimary)
                Text(words).font(.subheadline).foregroundStyle(Color.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
