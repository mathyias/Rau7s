import SwiftUI
import FirebaseFirestore

@MainActor
final class SocialStore: ObservableObject {
    @Published private(set) var library: Library
    @Published var problem: String?
    @Published var cameraPresented = false
    @Published var loading = false
    @Published var syncError: String?
    private var cloud: FirebaseLibrary?
    private let disk = PhotoDisk(root: URL.applicationSupportDirectory.appending(path: "RAU7S"))
    private var loaded = false

    init(cloud: FirebaseLibrary? = nil) {
        self.cloud = cloud
        if let cloud {
            library = Library(viewer: cloud.viewer, profiles: [:], posts: [], edges: [:], sharing: [], allowedBy: [])
            loading = true
            cloud.start(self)
        } else {
            library = Library()
            do {
                library = try disk.read()
                loaded = true
            } catch {
                problem = "Nie udało się odczytać biblioteki. Zapis jest wstrzymany, żeby chronić Twoje zdjęcia."
            }
        }
    }

    var isCloud: Bool { cloud != nil }
    var posts: [Post] { library.posts }
    var viewer: Person { library.viewer }
    var people: [Person] { cloud?.people ?? Person.localAccounts }
    func receive(_ state: Library) { if state.viewer == cloud?.viewer { library = state } }
    func reconnect() {
        guard let cloud else { return }
        cloud.stop()
        let replacement = FirebaseLibrary(uid: viewer.id)
        self.cloud = replacement
        loading = true
        syncError = nil
        library = Library(viewer: viewer, profiles: [:], posts: [], edges: [:], sharing: [], allowedBy: [])
        replacement.start(self)
    }

    func close() { cloud?.stop() }
    func showComments(_ id: String) { cloud?.showComments(id) }
    func hideComments(_ id: String) { cloud?.hideComments(id) }
    func name(_ person: Person) -> String { library.profile(person).name }
    func handle(_ person: Person) -> String { "@" + library.profile(person).handle }
    func bio(_ person: Person) -> String { library.profile(person).bio }
    func avatarPostID(_ person: Person) -> String? { library.profile(person).avatarPostID }
    func avatar(_ person: Person) -> URL? {
        guard let id = avatarPostID(person), let post = library.post(id), post.author == person else { return nil }
        return photo(post)
    }

    func photo(_ post: Post) -> URL? {
        if let cloud { return cloud.publicURL(post) }
        return disk.photo(for: post)
    }

    func film(_ post: Post) -> [URL] {
        if let cloud { return cloud.frames(post, editing: false) }
        return disk.film(for: post.id, in: library)
    }

    func originals(_ post: Post) -> [URL] {
        if let cloud { return cloud.frames(post, editing: true) }
        return disk.originals(for: post.id, in: library)
    }

    func relation(to person: Person) -> Relation { library.relation(to: person) }
    func sharesFilm(with person: Person) -> Bool { library.sharesFilm(with: person) }

    private func save(_ change: (inout Library) throws -> Void) throws {
        guard loaded, !isCloud else { throw CocoaError(.fileWriteNoPermission) }
        var next = library
        try change(&next)
        try disk.write(next)
        library = next
    }

    private func apply(_ local: (inout Library) -> Void,
                       remote: @escaping @MainActor (FirebaseLibrary) async throws -> Void) {
        if let cloud {
            Task {
                do {
                    try cloud.requireSession()
                    try await remote(cloud)
                } catch { problem = CloudFailure.describe(error) }
            }
        } else {
            do { try save(local) } catch { problem = error.localizedDescription }
        }
    }

    func updateProfile(name: String, handle: String, bio: String, avatarPostID: String?) async throws {
        if let cloud {
            try cloud.requireSession()
            do {
                try await FirebaseLibrary.saveProfile(uid: viewer.id, name: name, handle: handle,
                    bio: bio, avatarPostID: avatarPostID, previous: library.profile(viewer).handle)
            } catch { throw CloudFailure(CloudFailure.describe(error)) }
        } else {
            try save { try $0.editProfile(name: name, handle: handle, bio: bio, avatarPostID: avatarPostID) }
        }
    }

    func switchAccount(to person: Person) {
        guard !isCloud, people.contains(person) else { return }
        do { try save { $0.switchAccount(to: person) } } catch { problem = error.localizedDescription }
    }

    func setRelation(_ relation: Relation, to person: Person) {
        apply({ $0.setRelation(relation, to: person) }) { try await $0.relation(relation, to: person) }
    }

    func shareFilm(_ allowed: Bool, with person: Person) {
        apply({ $0.shareFilm(allowed, with: person) }) { try await $0.grant(allowed, to: person) }
    }

    func toggleLike(_ id: String) {
        guard let post = library.post(id) else { return }
        let value = !post.liked(by: viewer)
        apply({ $0.toggleLike(id) }) { try await $0.like(value, id: id) }
    }

    func toggleSave(_ id: String) {
        guard let post = library.post(id) else { return }
        let value = !post.saved(by: viewer)
        apply({ $0.toggleSave(id) }) { try await $0.bookmark(value, id: id) }
    }

    func setFilmPrivate(_ value: Bool, on id: String) {
        guard library.post(id)?.author == viewer else { return }
        apply({ $0.setFilmPrivate(value, on: id) }) {
            try await $0.posts.document(id).updateData(["privateFilm": value])
        }
    }

    func removeComment(_ commentID: UUID, on id: String) {
        apply({ $0.removeComment(commentID, on: id) }) {
            try await $0.posts.document(id).collection("comments").document(commentID.uuidString).delete()
        }
    }

    func comment(_ text: String, on id: String) async -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        do {
            guard cleaned.count <= 3000 else { throw CloudFailure("Skróć komentarz do 3000 znaków.") }
            if let cloud {
                try cloud.requireSession()
                try await cloud.comment(cleaned, on: id)
            } else { try save { $0.comment(cleaned, on: id) } }
            return true
        } catch {
            problem = CloudFailure.describe(error)
            return false
        }
    }

    func openCamera() { cameraPresented = true }

    func publish(main: Data, film: [Data], caption: String, privateFilm: Bool) async throws {
        if let cloud {
            do { try await cloud.publish(main: main, film: film, caption: caption, privateFilm: privateFilm) }
            catch { throw CloudFailure(CloudFailure.describe(error)) }
        } else {
            guard loaded else { throw CocoaError(.fileWriteNoPermission) }
            library = try disk.publish(main: main, film: film, caption: caption, privateFilm: privateFilm, into: library)
        }
    }

    func edit(_ id: String, replacement: Data?, caption: String) async throws {
        if let cloud {
            guard let post = library.post(id) else { throw LibraryError.forbidden }
            do { try await cloud.edit(post, replacement: replacement, caption: caption) }
            catch { throw CloudFailure(CloudFailure.describe(error)) }
        } else {
            guard loaded else { throw CocoaError(.fileWriteNoPermission) }
            library = try disk.edit(id, main: replacement, caption: caption, in: library)
        }
    }

    func remove(_ id: String) {
        if let cloud, let post = library.post(id) {
            Task {
                do { try await cloud.remove(post) }
                catch { problem = CloudFailure.describe(error) }
            }
        } else if loaded {
            do { library = try disk.delete(id, in: library) }
            catch { problem = "Nie udało się usunąć zdjęcia. \(error.localizedDescription)" }
        }
    }
}
