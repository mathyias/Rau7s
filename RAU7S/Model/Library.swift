#if canImport(SwiftUI)
import SwiftUI
#else
import Foundation
#endif

// Single-value Codable preserves accounts, posts and reactions from the offline builds.
struct Person: RawRepresentable, Hashable, Codable, Identifiable {
    let rawValue: String
    static let leo = Person(rawValue: "leo")
    static let iga = Person(rawValue: "iga")
    static let max = Person(rawValue: "max")
    static let me = Person(rawValue: "me")
    static let localAccounts: [Person] = [.leo, .iga, .max, .me]
    var id: String { rawValue }

    var initialProfile: ProfileData {
        switch self {
        case .leo: ProfileData(name: "Leo Santos", handle: "leoinmotion", bio: "Taniec i nocne spacery.", avatarPostID: "night")
        case .iga: ProfileData(name: "Iga Lis", handle: "igawedruje", bio: "Najchętniej w górach.", avatarPostID: "ridge")
        case .max: ProfileData(name: "Maks Nowak", handle: "maxanalog", bio: "Podróże na kliszy.", avatarPostID: "coast")
        case .me: ProfileData(name: "Alex", handle: "ja", bio: "", avatarPostID: nil)
        default: ProfileData(name: "Użytkownik", handle: "…", bio: "", avatarPostID: nil)
        }
    }
}

struct ProfileData: Codable {
    var name: String
    var handle: String
    var bio: String
    var avatarPostID: String?
}

enum Relation: String, Codable {
    case stranger, incoming, sent, friend
}

enum Sample: String, Codable {
    case night, ridge, coast
}

struct Comment: Codable, Identifiable {
    var id = UUID()
    let author: Person
    let text: String
}

struct Post: Identifiable, Codable {
    let id: String
    let author: Person
    var caption: String
    let sample: Sample?
    var likes = 0
    var comments: [Comment] = []
    var published: Date?
    var revision: UUID?
    var likedBy: Set<Person>?
    var savedBy: Set<Person>?
    var privateFilm: Bool?

    var likeCount: Int { likes + (likedBy?.count ?? 0) }
    func liked(by person: Person) -> Bool { likedBy?.contains(person) == true }
    func saved(by person: Person) -> Bool { savedBy?.contains(person) == true }

    static let examples = [
        Post(id: "night", author: .leo, caption: "Ostatni pociąg już odjechał. Został nam taniec.",
             sample: .night, likes: 128, comments: [
                Comment(author: .iga, text: "Te światła! Jak kadr z filmu."),
                Comment(author: .max, text: "Wracamy tam w piątek?")
             ]),
        Post(id: "ridge", author: .iga, caption: "Pięć minut różowego nieba nad Dolomitami.",
             sample: .ridge, likes: 76, comments: [
                Comment(author: .leo, text: "Dobrze było czekać do zachodu.")
             ]),
        Post(id: "coast", author: .max, caption: "Wzdłuż oceanu, bez planu. California 1.",
             sample: .coast, likes: 54)
    ]
}

enum LibraryError: LocalizedError {
    case forbidden, incomplete, name, handle, duplicate, bio

    var errorDescription: String? {
        switch self {
        case .forbidden: "Brak dostępu do tego zdjęcia."
        case .incomplete: "Brakuje klatek ujęcia. Zrób zdjęcie ponownie."
        case .name: "Nazwa musi zawierać od 1 do 50 znaków."
        case .handle: "Użyj od 1 do 30 liter, cyfr, kropek lub znaków podkreślenia."
        case .duplicate: "Ta nazwa użytkownika jest już zajęta."
        case .bio: "Skróć biogram do 160 znaków."
        }
    }
}

// One directed key per pair. Invitations are mirrored, film permissions are directional.
private struct Link: Hashable, Codable {
    let from: Person
    let to: Person
    var reversed: Link { Link(from: to, to: from) }
}

struct Library: Codable {
    private(set) var version = 2
    private(set) var viewer = Person.me
    private(set) var posts = Post.examples
    private var profiles: [Person: ProfileData] = [:]
    private var relationships: [Link: Relation] = [:]
    private var excluded: Set<Link> = []

    init() {
        connect(.friend, to: .iga)
        connect(.incoming, to: .leo)
    }

    // A cloud projection starts empty. No samples or offline permissions cross this boundary.
    init(viewer: Person, profiles: [Person: ProfileData], posts: [Post],
         edges: [Person: Relation], sharing: Set<Person>, allowedBy: Set<Person>) {
        self.viewer = viewer
        self.profiles = profiles
        self.posts = posts
        for (person, state) in edges where person != viewer {
            connect(state, to: person)
            if !sharing.contains(person) { excluded.insert(Link(from: viewer, to: person)) }
            if !allowedBy.contains(person) { excluded.insert(Link(from: person, to: viewer)) }
        }
    }

    // Build 1 kept a single account's reactions and relationships. Never reset its media.
    static func decode(_ data: Data) throws -> Library {
        struct Schema: Decodable { let version: Int? }
        struct Legacy: Decodable { let posts: [Post]; let relations: [Person: Relation] }
        struct Reactions: Decodable {
            struct Entry: Decodable { let liked: Bool }
            let posts: [Entry]
        }
        let decoder = JSONDecoder()
        if let version = try decoder.decode(Schema.self, from: data).version {
            guard version == 2 else { throw CocoaError(.fileReadCorruptFile) }
            return try decoder.decode(Self.self, from: data)
        }
        let legacy = try decoder.decode(Legacy.self, from: data)
        let reactions = try decoder.decode(Reactions.self, from: data)
        var value = Library()
        value.relationships.removeAll()
        value.posts = legacy.posts
        for i in value.posts.indices where reactions.posts[i].liked { value.posts[i].likedBy = [.me] }
        for (person, state) in legacy.relations { value.connect(state, to: person) }
        return value
    }

    func profile(_ person: Person) -> ProfileData { profiles[person] ?? person.initialProfile }
    func post(_ id: String) -> Post? { posts.first { $0.id == id } }
    mutating func switchAccount(to person: Person) { viewer = person }

    mutating func editProfile(name: String, handle: String, bio: String, avatarPostID: String?) throws {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var user = handle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if user.hasPrefix("@") { user.removeFirst() }
        guard (1...50).contains(title.count), !title.contains(where: { $0.isNewline }) else { throw LibraryError.name }
        guard (1...30).contains(user.count),
              user.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" })
        else { throw LibraryError.handle }
        guard !Person.localAccounts.contains(where: { $0 != viewer && profile($0).handle == user })
        else { throw LibraryError.duplicate }
        guard bio.count <= 160 else { throw LibraryError.bio }
        if let avatarPostID, post(avatarPostID)?.author != viewer { throw LibraryError.forbidden }
        profiles[viewer] = ProfileData(name: title, handle: user,
                                       bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
                                       avatarPostID: avatarPostID)
    }

    func relation(to person: Person) -> Relation { relationships[Link(from: viewer, to: person)] ?? .stranger }

    private mutating func connect(_ relation: Relation, to person: Person) {
        let link = Link(from: viewer, to: person)
        relationships[link] = relation
        relationships[link.reversed] = relation == .sent ? .incoming : (relation == .incoming ? .sent : relation)
    }

    mutating func setRelation(_ relation: Relation, to person: Person) {
        guard person != viewer else { return }
        switch (self.relation(to: person), relation) {
        case (.stranger, .sent), (.incoming, .friend), (_, .stranger): connect(relation, to: person)
        default: break
        }
    }

    func sharesFilm(with person: Person) -> Bool {
        relation(to: person) == .friend && !excluded.contains(Link(from: viewer, to: person))
    }

    mutating func shareFilm(_ allowed: Bool, with person: Person) {
        guard relation(to: person) == .friend else { return }
        let link = Link(from: viewer, to: person)
        if allowed { excluded.remove(link) } else { excluded.insert(link) }
    }

    func canViewFilm(of id: String) -> Bool {
        guard let post = post(id) else { return false }
        if viewer == post.author { return true }
        return post.privateFilm != true && relation(to: post.author) == .friend &&
            !excluded.contains(Link(from: post.author, to: viewer))
    }

    mutating func setFilmPrivate(_ isPrivate: Bool, on id: String) {
        guard let i = posts.firstIndex(where: { $0.id == id && $0.author == viewer }) else { return }
        posts[i].privateFilm = isPrivate
    }

    mutating func toggleLike(_ id: String) {
        guard let i = posts.firstIndex(where: { $0.id == id }) else { return }
        var people = posts[i].likedBy ?? []
        if !people.insert(viewer).inserted { people.remove(viewer) }
        posts[i].likedBy = people
    }

    mutating func toggleSave(_ id: String) {
        guard let i = posts.firstIndex(where: { $0.id == id }) else { return }
        var people = posts[i].savedBy ?? []
        if !people.insert(viewer).inserted { people.remove(viewer) }
        posts[i].savedBy = people
    }

    mutating func comment(_ text: String, on id: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = posts.firstIndex(where: { $0.id == id }) else { return }
        posts[i].comments.append(Comment(author: viewer, text: clean))
    }

    mutating func removeComment(_ commentID: UUID, on id: String) {
        guard let i = posts.firstIndex(where: { $0.id == id }) else { return }
        let owner = posts[i].author == viewer
        posts[i].comments.removeAll { $0.id == commentID && (owner || $0.author == viewer) }
    }

    fileprivate mutating func publish(_ id: String, caption: String) {
        posts.insert(Post(id: id, author: viewer, caption: caption, sample: nil, published: Date()), at: 0)
    }

    fileprivate mutating func revise(_ id: String, caption: String, revision: UUID?) throws {
        guard let i = posts.firstIndex(where: { $0.id == id && $0.author == viewer }) else { throw LibraryError.forbidden }
        posts[i].caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        posts[i].revision = revision
    }

    fileprivate mutating func remove(_ id: String) throws {
        guard let i = posts.firstIndex(where: { $0.id == id && $0.author == viewer }) else { throw LibraryError.forbidden }
        var data = profile(viewer)
        if data.avatarPostID == id { data.avatarPostID = nil; profiles[viewer] = data }
        posts.remove(at: i)
    }
}

struct PhotoDisk {
    let root: URL
    private var index: URL { root.appendingPathComponent("library.json") }
    private func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }

    func read() throws -> Library {
        guard FileManager.default.fileExists(atPath: index.path) else { return Library() }
        let state = try Library.decode(Data(contentsOf: index))
        guard Set(state.posts.map(\.id)).count == state.posts.count,
              state.posts.allSatisfy({ post in
                  if let sample = post.sample { return post.id == sample.rawValue }
                  return UUID(uuidString: post.id) != nil
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return state
    }

    func write(_ value: Library) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: index, options: .atomic)
    }

    func publish(main: Data, film: [Data], caption: String, privateFilm: Bool = false, into value: Library) throws -> Library {
        guard film.count == 5, !main.isEmpty, film.allSatisfy({ !$0.isEmpty }) else { throw LibraryError.incomplete }
        let id = UUID().uuidString
        let dir = folder(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try main.write(to: dir.appendingPathComponent("public.jpg"))
            for (i, data) in film.enumerated() {
                try data.write(to: dir.appendingPathComponent("frame\(i).jpg"))
            }
            var next = value
            next.publish(id, caption: caption.trimmingCharacters(in: .whitespacesAndNewlines))
            next.setFilmPrivate(privateFilm, on: id)
            try write(next)
            return next
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    // Keep the old image available until the new index has been committed.
    func edit(_ id: String, main: Data?, caption: String, in state: Library) throws -> Library {
        guard let post = state.post(id), post.author == state.viewer else { throw LibraryError.forbidden }
        var next = state
        let revision = main == nil ? post.revision : UUID()
        try next.revise(id, caption: caption, revision: revision)
        guard let main, let revision else { try write(next); return next }
        guard !main.isEmpty else { throw LibraryError.incomplete }
        let file = folder(id).appendingPathComponent(revision.uuidString + ".jpg")
        try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
        try main.write(to: file, options: .atomic)
        do { try write(next) } catch { try? FileManager.default.removeItem(at: file); throw error }
        if post.sample == nil || post.revision != nil, let old = photo(for: post) {
            try? FileManager.default.removeItem(at: old)
        }
        return next
    }

    func delete(_ id: String, in state: Library) throws -> Library {
        var next = state
        try next.remove(id)
        try write(next)
        try? FileManager.default.removeItem(at: folder(id))
        return next
    }

    func photo(for post: Post) -> URL? {
        if let revision = post.revision { return folder(post.id).appendingPathComponent(revision.uuidString + ".jpg") }
        if let sample = post.sample { return resource(sample, 2) }
        return folder(post.id).appendingPathComponent("public.jpg")
    }

    func film(for id: String, in state: Library) -> [URL] {
        guard state.canViewFilm(of: id), let post = state.post(id) else { return [] }
        return frames([0, 1, 3, 4], post)
    }

    func originals(for id: String, in state: Library) -> [URL] {
        guard let post = state.post(id), post.author == state.viewer else { return [] }
        return frames(Array(0...4), post)
    }

    private func frames(_ indices: [Int], _ post: Post) -> [URL] {
        let urls = indices.compactMap { i -> URL? in
            if let sample = post.sample { return resource(sample, i) }
            return folder(post.id).appendingPathComponent("frame\(i).jpg")
        }
        return urls.count == indices.count ? urls : []
    }

    private func resource(_ sample: Sample, _ index: Int) -> URL? {
        Bundle.main.url(forResource: "\(sample.rawValue)\(index)", withExtension: "jpg")
    }
}
