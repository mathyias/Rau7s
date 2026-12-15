import SwiftUI

@main
@MainActor
struct RAU7SApp: App {
    @StateObject private var store = SocialStore()

    var body: some Scene {
        WindowGroup {
            FeedView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(.lime)
        }
    }
}

@MainActor
final class SocialStore: ObservableObject {
    @Published private(set) var library = Library()
    @Published var problem: String?
    @Published private var previews: [String: Bool] = [:]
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

    func photo(_ post: Post) -> URL? { disk.photo(for: post) }

    func showsFilm(_ post: Post) -> Bool {
        library.canViewFilm(of: post, preview: previews[post.id])
    }

    func film(_ post: Post) -> [URL] {
        disk.film(for: post, in: library, preview: previews[post.id])
    }

    func preview(_ friend: Bool, for post: Post) {
        guard post.sample != nil else { return }
        previews[post.id] = friend
    }

    @discardableResult
    func update(_ change: (inout Library) -> Void) -> Bool {
        guard loaded else { problem = "Biblioteka jest tylko do odczytu."; return false }
        var copy = library
        change(&copy)
        do {
            try disk.write(copy)
            library = copy
            return true
        } catch {
            problem = "Błąd zapisu. \(error.localizedDescription)"
            return false
        }
    }

    func setRelation(_ relation: Relation, to person: Person) {
        if update({ $0.setRelation(relation, to: person) }) {
            for post in posts where post.author == person { previews[post.id] = nil }
        }
    }

    func publish(main: Data, film: [Data], caption: String) throws {
        guard loaded else { throw CocoaError(.fileWriteNoPermission) }
        library = try disk.publish(main: main, film: film, caption: caption, into: library)
    }
}
