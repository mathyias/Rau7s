import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage
import SwiftUI

/// An advertisement in the feed, put there on the admin page (functions/ads.js).
struct FeedAd: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let text: String
    let button: String
    let link: URL
    var picture: URL?
}

/// Which advertisements the feed shows, and how often. Turned off there are none, and nothing is asked for.
@MainActor
final class AdShelf: ObservableObject {
    static let shared = AdShelf()
    @Published private(set) var every = 0
    @Published private(set) var ads: [FeedAd] = []
    private var listener: ListenerRegistration?
    private var marked: Set<String> = []
    private var round = 0
    var on: Bool { !ads.isEmpty && every > 0 }

    func start() {
        stop()
        #if DEBUG
        if ScreenTour.screen != nil { return }
        #endif
        listener = Firestore.firestore().collection("config").document("ads").addSnapshotListener { [weak self] entry, _ in
            guard let entry else { return }
            let on = entry.get("on") as? Bool ?? false
            let every = entry.get("every") as? Int ?? 10
            Task { @MainActor in await self?.set(on: on, every: max(4, every)) }
        }
    }

    func stop() {
        listener?.remove()
        listener = nil
        round += 1
        ads = []
        marked = []
    }

    private func set(on: Bool, every: Int) async {
        round += 1
        let mine = round
        guard on else { ads = []; return }
        guard let rows = try? await Firestore.firestore().collection("ads").whereField("active", isEqualTo: true)
            .limit(to: 20).getDocuments(source: .server), mine == round else { return }
        self.every = every
        ads = rows.documents.compactMap { row in
            let data = row.data()
            guard let title = data["title"] as? String, let address = data["link"] as? String,
                  let link = URL(string: address), link.scheme == "https" else { return nil }
            return FeedAd(id: row.documentID, title: title, text: data["text"] as? String ?? "", button: data["button"] as? String ?? "",
                          link: link, picture: URL(string: Storage.storage().reference(withPath: "ads/\(row.documentID).jpg").description))
        }.shuffled()
    }

    func ad(_ page: String) -> FeedAd? {
        guard let number = AdPlaces.number(page), !ads.isEmpty else { return nil }
        return ads[number % ads.count]
    }

    /// Once for each person: "views" or "taps". Nothing else is kept about whoever looked.
    func mark(_ ad: FeedAd, _ kind: String) {
        guard let viewer = Auth.auth().currentUser?.uid, marked.insert(kind + ad.id).inserted else { return }
        #if DEBUG
        if ScreenTour.screen != nil { return }
        #endif
        // A second time is refused, and that is fine.
        Firestore.firestore().collection("ads").document(ad.id).collection(kind).document(viewer)
            .setData(["at": FieldValue.serverTimestamp()]) { _ in }
    }

    #if DEBUG
    func pose(_ picture: URL?) {
        every = 1
        ads = [FeedAd(id: "sample", title: "Corner Bakery", text: "Fresh bread every morning. Show this post and get a coffee for free.",
                      button: "", link: URL(string: "https://whostrendy.com")!, picture: picture)]
    }
    #endif
}

/// A page of the feed with an advertisement: laid out like a post, and always signed as what it is.
struct AdPage: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var shelf = AdShelf.shared
    let page: String
    let size: CGSize
    let focus: FeedFocus

    private var picture: CGFloat { max(160, min(size.width * 1.25, size.height - 150)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let ad = shelf.ad(page) {
                Button { open(ad) } label: {
                    Photo(url: ad.picture).background(Color.surface)
                        .frame(width: size.width, height: picture).clipped().contentShape(Rectangle())
                }
                .accessibilityLabel(ad.title)
                .background { FocusMark(focus: focus, id: page) }
                .modifier(InView { on in
                    focus.see(page, on)
                    if on { shelf.mark(ad, "views") }
                })
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Reklama").font(.caption.weight(.semibold)).foregroundStyle(Color.textSecondary)
                        Text(verbatim: ad.title).font(.heading(17)).foregroundStyle(Color.textPrimary).lineLimit(1)
                        if !ad.text.isEmpty {
                            Text(verbatim: ad.text).font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(3)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { open(ad) } label: {
                        Text(verbatim: ad.button.isEmpty ? String(localized: "Zobacz") : ad.button).lineLimit(1)
                    }
                    .buttonStyle(PrimaryButton())
                    .fixedSize()
                }
                .padding(.horizontal, 14).padding(.top, 10)
            }
            Spacer(minLength: 0)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(width: size.width, height: picture + 128, alignment: .topLeading)
        .clipped()
        .buttonStyle(.plain)
    }

    private func open(_ ad: FeedAd) {
        shelf.mark(ad, "taps")
        openURL(ad.link)
    }
}
