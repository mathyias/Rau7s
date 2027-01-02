import FirebaseFirestore
import SwiftUI

/// What the viewer has done, from the newest on: the posts they gave a heart and the comments they wrote.
@MainActor final class OwnActivity: ObservableObject {
    enum Kind { case hearts, comments }
    struct Row: Identifiable, Equatable {
        /// Where it lies: a comment and a heart may be under the same post.
        let id: String
        let post: String
        var comment: Comment?
    }

    @Published private(set) var rows: [Row] = []
    /// The first page has come.
    @Published private(set) var loaded = false
    @Published private(set) var failed = false
    private(set) var more = false
    private var last: DocumentSnapshot?
    private let kind: Kind
    private static let page = 30

    init(_ kind: Kind) { self.kind = kind }

    private func query(_ viewer: Person) -> Query {
        let db = Firestore.firestore()
        switch kind {
        case .hearts: return db.collectionGroup("likes").whereField("uid", isEqualTo: viewer.id).order(by: "at", descending: true)
        case .comments: return db.collectionGroup("comments").whereField("author", isEqualTo: viewer.id).order(by: "created", descending: true)
        }
    }

    /// Asked again whenever the page is shown: a heart may have been taken back on the post that was opened from here.
    func refresh(_ store: SocialStore) async {
        do {
            let found = try await query(store.viewer).limit(to: Self.page).getDocuments()
            let fresh = found.documents.compactMap(Self.row)
            await store.fetch(posts: fresh.map(\.post))
            if !loaded || Array(rows.prefix(fresh.count)) != fresh {
                rows = fresh
                last = found.documents.last
                more = found.documents.count == Self.page
            }
            loaded = true
            failed = false
        } catch {
            if !Task.isCancelled, !loaded { failed = true }
        }
    }

    func further(_ store: SocialStore) async {
        guard more, let last else { return }
        guard let found = try? await query(store.viewer).start(afterDocument: last).limit(to: Self.page).getDocuments() else { return }
        let next = found.documents.compactMap(Self.row)
        await store.fetch(posts: next.map(\.post))
        // The list may have begun anew meanwhile.
        guard last.reference == self.last?.reference else { return }
        self.last = found.documents.last ?? last
        more = found.documents.count == Self.page
        rows += next
    }

    private static func row(_ found: QueryDocumentSnapshot) -> Row? {
        guard let post = found.reference.parent.parent, post.parent.collectionID == "posts" else { return nil }
        guard found.reference.parent.collectionID == "comments" else { return Row(id: post.documentID, post: post.documentID) }
        guard let comment = FirebaseLibrary.comment(found) else { return nil }
        return Row(id: found.documentID, post: post.documentID, comment: comment)
    }
}
