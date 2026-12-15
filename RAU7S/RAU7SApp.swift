import SwiftUI

@main
@MainActor
struct RAU7SApp: App {
    @StateObject private var store = SocialStore()

    var body: some Scene {
        WindowGroup {
            FeedView()
                .id(store.viewer)
                .environmentObject(store)
                .tint(Color.primary)
        }
    }
}

@MainActor
final class SocialStore: ObservableObject {
    @Published private(set) var library = Library()
    @Published var problem: String?
    @Published var cameraPresented = false
    private let disk = PhotoDisk(root: URL.applicationSupportDirectory.appending(path: "RAU7S"))
    private var loaded = false

    init() {
        do {
            library = try disk.read()
            loaded = true
        } catch {
            problem = "Nie udało się odczytać biblioteki. Zapis jest wstrzymany, żeby chronić Twoje zdjęcia. Otwórz aplikację ponownie."
        }
    }

    var posts: [Post] { library.posts }
    var viewer: Person { library.viewer }
    func name(_ person: Person) -> String { library.profile(person).name }
    func handle(_ person: Person) -> String { "@" + library.profile(person).handle }
    func bio(_ person: Person) -> String { library.profile(person).bio }
    func avatarPostID(_ person: Person) -> String? { library.profile(person).avatarPostID }
    func avatar(_ person: Person) -> URL? {
        guard let id = avatarPostID(person), let post = library.post(id), post.author == person else { return nil }
        return photo(post)
    }

    func photo(_ post: Post) -> URL? { disk.photo(for: post) }
    func film(_ post: Post) -> [URL] { disk.film(for: post.id, in: library) }
    func originals(_ post: Post) -> [URL] { disk.originals(for: post.id, in: library) }
    func relation(to person: Person) -> Relation { library.relation(to: person) }
    func sharesFilm(with person: Person) -> Bool { library.sharesFilm(with: person) }

    private func ensureWritable() throws {
        guard loaded else { throw CocoaError(.fileWriteNoPermission) }
    }

    private func save(_ change: (inout Library) throws -> Void) throws {
        try ensureWritable()
        var next = library
        try change(&next)
        try disk.write(next)
        library = next
    }

    @discardableResult
    func update(_ change: (inout Library) -> Void) -> Bool {
        do {
            try save(change)
            return true
        } catch {
            problem = "Błąd zapisu. \(error.localizedDescription)"
            return false
        }
    }

    func updateProfile(name: String, handle: String, bio: String, avatarPostID: String?) throws {
        try save { try $0.editProfile(name: name, handle: handle, bio: bio, avatarPostID: avatarPostID) }
    }

    func switchAccount(to person: Person) { update { $0.switchAccount(to: person) } }
    func setRelation(_ relation: Relation, to person: Person) { update { $0.setRelation(relation, to: person) } }
    func shareFilm(_ allowed: Bool, with person: Person) { update { $0.shareFilm(allowed, with: person) } }
    func openCamera() { cameraPresented = true }

    func publish(main: Data, film: [Data], caption: String) throws {
        try ensureWritable()
        library = try disk.publish(main: main, film: film, caption: caption, into: library)
    }

    func edit(_ id: String, replacement: Data?, caption: String) throws {
        try ensureWritable()
        library = try disk.edit(id, main: replacement, caption: caption, in: library)
    }

    func remove(_ id: String) {
        do {
            try ensureWritable()
            library = try disk.delete(id, in: library)
        } catch {
            problem = "Nie udało się usunąć zdjęcia. \(error.localizedDescription)"
        }
    }
}
