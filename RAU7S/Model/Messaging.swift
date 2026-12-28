import Combine
import FirebaseFirestore
import SwiftUI

struct MessageThread: Identifiable, Equatable {
    let id: String
    let other: Person
    var last: String
    var lastFrom: Person?
    var updated: Date?
    /// "open", "request" (waiting for the recipient) or "declined".
    var status: String
    var starter: Person
    var seen: Date?
    /// When the person hid or deleted the conversation. A newer message brings it back to the list.
    var hidden: Date?
    /// Messages up to this moment are gone for this person (the conversation was deleted).
    var cleared: Date?

    /// True while the person has hidden it and nothing newer has come.
    var isHidden: Bool {
        guard let hidden else { return false }
        return (updated ?? .distantFuture) <= hidden
    }

    /// True while the person has deleted it and nothing newer has come: it belongs in no list, not even the hidden one.
    var isDeleted: Bool {
        guard let cleared else { return false }
        return (updated ?? .distantFuture) <= cleared
    }
}

struct ChatMessage: Identifiable, Equatable {
    let id: String
    let from: Person
    let text: String
    let created: Date?
    var gif: Gif?
}

/// Private conversations for the signed-in user. Friends talk right away; anyone else
/// writes a request that waits in the recipient's "Prośby" until it is accepted.
@MainActor
final class Messaging: ObservableObject {
    @Published private(set) var threads: [MessageThread] = []
    @Published private(set) var messages: [String: [ChatMessage]] = [:]

    private let me: Person
    private let db = Firestore.firestore()
    private var listener: ListenerRegistration?
    private var chatListeners: [String: ListenerRegistration] = [:]
    private var chatViews: [String: Int] = [:]
    private var marking: Set<String> = []
    /// The messages of open chats: the latest are followed, older ones come as somebody scrolls up to them.
    private var lists: [String: PagedList<ChatMessage, DocumentSnapshot>] = [:]
    private var turning: Set<String> = []
    private static let page = 40

    init(me: Person) { self.me = me }

    static func threadID(_ a: Person, _ b: Person) -> String {
        [a.id, b.id].sorted().joined(separator: "_")
    }

    /// Conversations that are not waiting for my decision.
    var conversations: [MessageThread] {
        threads.filter { !($0.status == "request" && $0.starter != me) && !$0.isHidden }
    }

    /// Conversations the person has hidden (a new message from the other side brings one back to the list).
    var hiddenConversations: [MessageThread] {
        threads.filter { $0.isHidden && !$0.isDeleted }
    }

    /// Requests from people who are not friends, waiting for me.
    var requests: [MessageThread] {
        threads.filter { $0.status == "request" && $0.starter != me && !$0.isHidden }
    }

    /// Conversations with something new in them. People who are blocked are in no list, so they count for nothing.
    func unreadCount(blocked: (Person) -> Bool) -> Int {
        threads.filter { !$0.isHidden && isUnread($0) && !blocked($0.other) }.count
    }

    func isUnread(_ thread: MessageThread) -> Bool {
        guard thread.lastFrom != nil, thread.lastFrom != me, let updated = thread.updated else { return false }
        return updated > (thread.seen ?? .distantPast)
    }

    func thread(with person: Person) -> MessageThread? {
        threads.first { $0.other == person }
    }

    #if DEBUG
    /// For the pictures of the website: made-up conversations with demo people instead of those of the test account.
    func pose(with people: [Person]) {
        let last = ["See you at the skatepark at six?", "That beach photo is unreal", "Sent you the song", "Okay, your turn now", "Best coffee in town, trust me", "I am so taking first place"]
        threads = zip(people, last).enumerated().map { place, one in
            let time = Date().addingTimeInterval(-540 * Double(1 + place * place * 6))
            return MessageThread(id: Self.threadID(me, one.0), other: one.0, last: one.1, lastFrom: one.0, updated: time,
                                 status: "open", starter: one.0, seen: place == 1 ? .distantPast : Date())
        }
        guard let first = threads.first else { return }
        let talk: [(Bool, String)] = [
            (false, "Did you see who leads the beach trend now?"), (true, "No way, who?"),
            (false, "Somebody new. One photo and straight to first place"), (true, "Love that. I am posting mine tonight"),
            (false, "Do it to the same song, it fits"), (true, "Already on it"), (false, last[0]),
        ]
        messages[first.id] = talk.enumerated().map { place, one in
            ChatMessage(id: "pose\(place)", from: one.0 ? me : first.other, text: one.1,
                        created: Date().addingTimeInterval(-60 * Double(9 + 2 * (talk.count - place))))
        }
    }
    #endif

    func start() {
        #if DEBUG
        if ScreenTour.clean { return }
        #endif
        guard listener == nil else { return }
        listener = db.collection("threads").whereField("members", arrayContains: me.id)
            .addSnapshotListener { [weak self] snapshot, _ in
                Task { @MainActor in
                    guard let self, let snapshot else { return }
                    self.threads = snapshot.documents.compactMap { self.parse($0) }
                        .sorted { ($0.updated ?? .distantFuture) > ($1.updated ?? .distantFuture) }
                }
            }
    }

    func stop() {
        listener?.remove()
        listener = nil
        for registration in chatListeners.values { registration.remove() }
        chatListeners = [:]
        chatViews = [:]
    }

    private func parse(_ row: QueryDocumentSnapshot) -> MessageThread? {
        let data = row.data(with: .estimate)
        guard let members = data["members"] as? [String],
              let otherID = members.first(where: { $0 != me.id }),
              let starter = data["starter"] as? String else { return nil }
        let seen = (data["seen"] as? [String: Any])?[me.id] as? Timestamp
        let hidden = (data["hidden"] as? [String: Any])?[me.id] as? Timestamp
        let cleared = (data["cleared"] as? [String: Any])?[me.id] as? Timestamp
        return MessageThread(
            id: row.documentID, other: Person(rawValue: otherID),
            last: data["last"] as? String ?? "",
            lastFrom: (data["lastFrom"] as? String).map { Person(rawValue: $0) },
            updated: (data["updated"] as? Timestamp)?.dateValue(),
            status: data["status"] as? String ?? "open",
            starter: Person(rawValue: starter), seen: seen?.dateValue(),
            hidden: hidden?.dateValue(), cleared: cleared?.dateValue()
        )
    }

    // The messages of a thread are listened to only while its screen is open.
    func open(_ id: String) {
        chatViews[id, default: 0] += 1
        guard chatListeners[id] == nil else { return }
        let query = db.collection("threads").document(id).collection("messages")
            .order(by: "created", descending: true).limit(to: Self.page)
        chatListeners[id] = query.addSnapshotListener { [weak self] snapshot, _ in
            Task { @MainActor in
                guard let self, let snapshot, self.chatViews[id] != nil else { return }
                self.lists[id, default: PagedList()].follow(snapshot.documents.compactMap(Self.message),
                                                            full: snapshot.documents.count >= Self.page,
                                                            last: snapshot.documents.last) { $0.created }
                self.settle(id)
            }
        }
    }

    nonisolated private static func message(_ row: QueryDocumentSnapshot) -> ChatMessage? {
        let data = row.data(with: .estimate)
        guard let from = data["from"] as? String, let text = data["text"] as? String else { return nil }
        return ChatMessage(id: row.documentID, from: Person(rawValue: from), text: text,
                           created: (data["created"] as? Timestamp)?.dateValue(), gif: Gif(data["gif"]))
    }

    /// Oldest first. What was deleted stays gone: messages up to the moment of the deletion are not shown, and nothing
    /// older than that is asked for.
    private func settle(_ id: String) {
        guard let all = lists[id]?.items else { return }
        let cleared = threads.first { $0.id == id }?.cleared
        let shown = all.filter { item in
            guard let cleared, let created = item.created else { return true }
            return created > cleared
        }
        if shown.count < all.count { lists[id]?.close() }
        messages[id] = shown.reversed()
    }

    func hasOlder(_ id: String) -> Bool { lists[id]?.more == true }

    func older(_ id: String) async {
        guard let list = lists[id], list.more, let cursor = list.cursor, turning.insert(id).inserted else { return }
        defer { turning.remove(id) }
        guard let page = try? await db.collection("threads").document(id).collection("messages")
            .order(by: "created", descending: true).start(afterDocument: cursor).limit(to: Self.page).getDocuments(),
              chatViews[id] != nil else { return }
        lists[id]?.append(page.documents.compactMap(Self.message), full: page.documents.count >= Self.page, last: page.documents.last)
        settle(id)
    }

    func close(_ id: String) {
        guard let count = chatViews[id] else { return }
        if count > 1 { chatViews[id] = count - 1; return }
        chatViews[id] = nil
        chatListeners.removeValue(forKey: id)?.remove()
        messages[id] = nil
        lists[id] = nil
    }

    func send(_ text: String, gif: Gif? = nil, to other: Person, friend: Bool) async throws {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        guard body.count <= 2000 else { throw LibraryError.message }
        let id = Self.threadID(me, other)
        let ref = db.collection("threads").document(id)
        let preview = String(body.prefix(200))
        let batch = db.batch()
        if threads.contains(where: { $0.id == id }) {
            batch.updateData(["last": preview, "lastFrom": me.id, "updated": FieldValue.serverTimestamp()],
                             forDocument: ref)
        } else {
            batch.setData([
                "members": [me.id, other.id].sorted(), "starter": me.id,
                "status": friend ? "open" : "request",
                "last": preview, "lastFrom": me.id, "updated": FieldValue.serverTimestamp(),
                "seen": [me.id: FieldValue.serverTimestamp()],
            ], forDocument: ref)
        }
        var line: [String: Any] = ["from": me.id, "text": body, "created": FieldValue.serverTimestamp()]
        if let gif { line["gif"] = gif.fields }
        batch.setData(line, forDocument: ref.collection("messages").document())
        try await batch.commit()
    }

    func respond(_ id: String, accept: Bool) async throws {
        try await db.collection("threads").document(id).updateData(["status": accept ? "open" : "declined"])
    }

    /// Hides the conversation from the list; it comes back when a new message arrives, or by hand.
    func hide(_ id: String) async throws {
        try await db.collection("threads").document(id).updateData(["hidden.\(me.id)": FieldValue.serverTimestamp()])
    }

    func unhide(_ id: String) async throws {
        try await db.collection("threads").document(id).updateData(["hidden.\(me.id)": FieldValue.delete()])
    }

    /// Deletes the conversation for this person: it leaves the list, and what was written so far is not shown again.
    /// The other person keeps their copy.
    func delete(_ id: String) async throws {
        try await db.collection("threads").document(id).updateData([
            "hidden.\(me.id)": FieldValue.serverTimestamp(), "cleared.\(me.id)": FieldValue.serverTimestamp()
        ])
    }

    func markSeen(_ id: String) {
        guard marking.insert(id).inserted else { return }
        Task { [weak self] in
            guard let self else { return }
            try? await self.db.collection("threads").document(id)
                .updateData(["seen.\(self.me.id)": FieldValue.serverTimestamp()])
            self.marking.remove(id)
        }
    }
}
