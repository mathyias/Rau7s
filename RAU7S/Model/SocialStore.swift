import Combine
import SwiftUI
import FirebaseFirestore

@MainActor
final class SocialStore: ObservableObject {
    @Published private(set) var library: Library
    @Published var problem: String?
    @Published var cameraPresented = false
    @Published var loading = true
    @Published var syncError: String?
    private var cloud: FirebaseLibrary
    let messaging: Messaging
    let notifications: Notifications
    private var forwarding = Set<AnyCancellable>()

    init(cloud: FirebaseLibrary) {
        self.cloud = cloud
        library = Library(viewer: cloud.viewer, profiles: [:], posts: [], edges: [:], allowedBy: [])
        messaging = Messaging(me: cloud.viewer)
        // Views read conversations through the store, so they refresh when messaging changes.
        notifications = Notifications(me: cloud.viewer)
        messaging.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &forwarding)
        notifications.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &forwarding)
        messaging.start()
        notifications.start()
        cloud.start(self)
    }

    var posts: [Post] { library.posts }
    var viewer: Person { library.viewer }
    var people: [Person] { cloud.people.filter { !library.isBlocked($0) } }
    var blockedPeople: [Person] { library.blockedPeople }
    func isBlocked(_ person: Person) -> Bool { library.isBlocked(person) }
    func receive(_ state: Library) { if state.viewer == cloud.viewer { library = state } }

    func reconnect() {
        cloud.stop()
        let replacement = FirebaseLibrary(uid: viewer.id)
        cloud = replacement
        loading = true
        syncError = nil
        library = Library(viewer: viewer, profiles: [:], posts: [], edges: [:], allowedBy: [])
        replacement.start(self)
    }

    func close() {
        cloud.stop()
        messaging.stop()
        notifications.stop()
    }
    func showComments(_ id: String) { cloud.showComments(id) }
    func hideComments(_ id: String) { cloud.hideComments(id) }
    func name(_ person: Person) -> String { library.profile(person).name }
    func handle(_ person: Person) -> String { "@" + library.profile(person).handle }
    func bio(_ person: Person) -> String { library.profile(person).bio }
    func avatarPostID(_ person: Person) -> String? { library.profile(person).avatarPostID }
    func acceptsInvites(_ person: Person) -> Bool { library.profile(person).acceptsInvites }
    func acceptsMessages(_ person: Person) -> Bool { library.profile(person).acceptsMessages }
    /// True when a new conversation with this person may be started.
    func canMessage(_ person: Person) -> Bool {
        person != viewer && !library.isBlocked(person) && library.profile(person).allowsMessages(fromFriend: relation(to: person) == .friend)
    }
    var messagesPolicy: String { library.profile(viewer).messages }
    /// The date the viewer's name can change again, or nil when it can change now.
    var nameUnlocks: Date? { library.profile(viewer).nameUnlocks() }
    func avatar(_ person: Person) -> URL? {
        guard let id = avatarPostID(person), let post = library.post(id), post.author == person else { return nil }
        return photo(post)
    }

    func photo(_ post: Post) -> URL? { cloud.publicURL(post) }
    func film(_ post: Post) -> [URL] { cloud.frames(post, editing: false) }
    func originals(_ post: Post) -> [URL] { cloud.frames(post, editing: true) }
    func relation(to person: Person) -> Relation { library.relation(to: person) }

    private func apply(_ remote: @escaping @MainActor (FirebaseLibrary) async throws -> Void) {
        let cloud = self.cloud
        Task {
            do {
                try cloud.requireSession()
                try await remote(cloud)
            } catch { problem = CloudFailure.describe(error) }
        }
    }

    func updateProfile(name: String, handle: String, bio: String, avatarPostID: String?) async throws {
        try cloud.requireSession()
        do {
            try await FirebaseLibrary.saveProfile(uid: viewer.id, name: name, handle: handle,
                bio: bio, avatarPostID: avatarPostID, previous: library.profile(viewer).handle)
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setBlocked(_ person: Person, _ value: Bool) async throws {
        try cloud.requireSession()
        do { try await cloud.block(person, value) }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setMessages(_ policy: String) async throws {
        try cloud.requireSession()
        do { try await cloud.setMessages(policy) }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setInvites(everyone: Bool) async throws {
        try cloud.requireSession()
        do { try await cloud.setInvites(everyone ? "everyone" : "nobody") }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func setRelation(_ relation: Relation, to person: Person) {
        apply { try await $0.relation(relation, to: person) }
    }

    func toggleLike(_ id: String) {
        guard let post = library.post(id) else { return }
        let value = !post.liked(by: viewer)
        apply { try await $0.like(value, id: id) }
    }

    func toggleSave(_ id: String) {
        guard let post = library.post(id) else { return }
        let value = !post.saved(by: viewer)
        apply { try await $0.bookmark(value, id: id) }
    }

    func removeComment(_ commentID: UUID, on id: String) {
        let replies = library.post(id)?.comments.filter { $0.parent == commentID }.map(\.id) ?? []
        apply { try await $0.removeComment([commentID] + replies, on: id) }
    }

    func comment(_ text: String, on id: String, parent: UUID? = nil) async -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        do {
            guard cleaned.count <= 3000 else { throw CloudFailure("Skróć komentarz do 3000 znaków.") }
            try cloud.requireSession()
            try await cloud.comment(cleaned, on: id, parent: parent)
            return true
        } catch {
            problem = CloudFailure.describe(error)
            return false
        }
    }

    func openCamera() { cameraPresented = true }

    func publish(main: Data, film: [Data], caption: String) async throws {
        do { try await cloud.publish(main: main, film: film, caption: caption) }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func edit(_ id: String, replacement: Data?, caption: String) async throws {
        guard let post = library.post(id) else { throw LibraryError.forbidden }
        do { try await cloud.edit(post, replacement: replacement, caption: caption) }
        catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func remove(_ id: String) {
        guard let post = library.post(id) else { return }
        let cloud = self.cloud
        Task {
            do { try await cloud.remove(post) }
            catch { problem = CloudFailure.describe(error) }
        }
    }
}
