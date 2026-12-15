#if canImport(SwiftUI)
import SwiftUI
#else
import Foundation
#endif

enum Person: String, CaseIterable, Codable, Identifiable {
    case leo, iga, max, me
    var id: String { rawValue }

    var name: String {
        switch self {
        case .leo: "Leo Santos"
        case .iga: "Iga Lis"
        case .max: "Maks Nowak"
        case .me: "Twój profil"
        }
    }

    var handle: String {
        switch self {
        case .leo: "@leoinmotion"
        case .iga: "@igawedruje"
        case .max: "@maxanalog"
        case .me: "@ja"
        }
    }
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
    let caption: String
    let sample: Sample?
    var likes = 0
    var liked = false
    var comments: [Comment] = []

    var likeCount: Int { likes + (liked ? 1 : 0) }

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

struct Library: Codable {
    private(set) var posts = Post.examples
    private var relations = [Person.iga: Relation.friend, .leo: .incoming]

    func relation(to person: Person) -> Relation { relations[person] ?? .stranger }

    mutating func setRelation(_ relation: Relation, to person: Person) {
        guard person != .me else { return }
        if relation == .friend && self.relation(to: person) != .incoming { return }
        relations[person] = relation
    }

    mutating func toggleLike(_ id: String) {
        guard let i = posts.firstIndex(where: { $0.id == id }) else { return }
        posts[i].liked.toggle()
    }

    mutating func comment(_ text: String, on id: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = posts.firstIndex(where: { $0.id == id }) else { return }
        posts[i].comments.append(Comment(author: .me, text: clean))
    }

    mutating func publish(_ id: String, caption: String) {
        posts.insert(Post(id: id, author: .me, caption: caption, sample: nil), at: 0)
    }

    func canViewFilm(of post: Post, preview: Bool?) -> Bool {
        if post.author == .me { return true }
        if post.sample != nil, let preview { return preview }
        return relation(to: post.author) == .friend
    }
}

// One directory per shutter press. No path to an unedited frame is used for sharing.
struct PhotoDisk {
    let root: URL

    private var index: URL { root.appendingPathComponent("library.json") }
    private func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }

    func read() throws -> Library {
        guard FileManager.default.fileExists(atPath: index.path) else { return Library() }
        let state = try JSONDecoder().decode(Library.self, from: Data(contentsOf: index))
        guard !state.posts.isEmpty,
              Set(state.posts.map(\.id)).count == state.posts.count,
              state.posts.allSatisfy({ post in
                  if let sample = post.sample { return post.id == sample.rawValue && post.author != .me }
                  return UUID(uuidString: post.id) != nil && post.author == .me
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return state
    }

    func write(_ value: Library) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: index, options: .atomic)
    }

    enum CaptureError: LocalizedError {
        case incomplete
        var errorDescription: String? { "Brakuje klatek ujęcia. Zrób zdjęcie ponownie." }
    }

    func publish(main: Data, film: [Data], caption: String, into value: Library) throws -> Library {
        guard film.count == 5, !main.isEmpty, film.allSatisfy({ !$0.isEmpty }) else {
            throw CaptureError.incomplete
        }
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
            try write(next)
            return next
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    func photo(for post: Post) -> URL? {
        if let sample = post.sample { return resource(sample, 2) }
        return folder(post.id).appendingPathComponent("public.jpg")
    }

    func film(for post: Post, in value: Library, preview: Bool?) -> [URL] {
        guard value.canViewFilm(of: post, preview: preview) else { return [] }
        if let sample = post.sample { return (0...4).compactMap { resource(sample, $0) } }
        return (0...4).map { folder(post.id).appendingPathComponent("frame\($0).jpg") }
    }

    private func resource(_ sample: Sample, _ index: Int) -> URL? {
        Bundle.main.url(forResource: "\(sample.rawValue)\(index)", withExtension: "jpg")
    }
}
