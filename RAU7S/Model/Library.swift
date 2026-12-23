#if canImport(SwiftUI)
import SwiftUI
#else
import Foundation
#endif

/// A user id (the Firebase Auth uid).
struct Person: RawRepresentable, Hashable, Codable, Identifiable {
    let rawValue: String
    var id: String { rawValue }

    /// Shown until the real profile document has arrived.
    var placeholderProfile: ProfileData {
        ProfileData(name: String(localized: "Użytkownik"), handle: "…", bio: "", avatarPostID: nil)
    }
}

struct ProfileData: Codable {
    var name: String
    var handle: String
    var bio: String
    var avatarPostID: String?
    /// When the nickname (handle) was last changed; it can change once every 30 days. The name changes freely.
    var handleChanged: Date?
    /// Who may send this person an invitation: "everyone" or "nobody".
    var invites = "everyone"
    /// Who may write to this person: "everyone" (strangers land in requests), "friends" or "nobody".
    var messages = "everyone"
    /// A profile picture chosen from the gallery: the id of its file under avatars/{uid}/ in Storage.
    var avatarFile: String?

    static let handleCooldown: TimeInterval = 30 * 24 * 3600

    /// The first moment the nickname can change again, or nil when it can change now.
    func handleUnlocks(now: Date = Date()) -> Date? {
        guard let handleChanged else { return nil }
        let unlock = handleChanged.addingTimeInterval(Self.handleCooldown)
        return unlock > now ? unlock : nil
    }

    var acceptsInvites: Bool { invites != "nobody" }
    var acceptsMessages: Bool { messages != "nobody" }

    func allowsMessages(fromFriend: Bool) -> Bool {
        messages == "everyone" || (messages == "friends" && fromFriend)
    }
}

enum Relation: String, Codable {
    case stranger, incoming, sent, friend
}

struct Comment: Codable, Identifiable, Equatable {
    var id = UUID()
    let author: Person
    let text: String
    /// Set on a reply; it points at a top-level comment (replies do not nest).
    var parent: UUID?
    var created: Date?
    var likedBy: Set<Person>?
    /// The number of likes as the preview on the post says it, before the whole thread is loaded.
    var likes: Int?

    var likeCount: Int { likedBy?.count ?? likes ?? 0 }
    func liked(by person: Person) -> Bool { likedBy?.contains(person) == true }
}

/// The song of a post: which one, where its fifteen seconds begin, and whether its words run over the photo.
struct PostMusic: Codable, Equatable, Sendable {
    var song: String
    var start: Double
    var words = true
}

/// A post that is a film. The photo of the post is then its first picture.
struct PostFilm: Codable, Equatable, Sendable {
    /// In seconds.
    var length: Double
    var sound: Bool
}

struct Post: Identifiable, Codable, Equatable {
    let id: String
    let author: Person
    var caption: String
    var likes = 0
    var comments: [Comment] = []
    var published: Date?
    var revision: UUID?
    var likedBy: Set<Person>?
    var savedBy: Set<Person>?
    /// New posts carry a small preview file next to the full photo; older posts only have the full one.
    var hasThumb = false
    /// The moment around the photo is a recording. Older posts have four single frames instead.
    var hasLive = false
    var music: PostMusic?
    var film: PostFilm?
    /// What the post document says about its talk, so that a card has something to show before its comments are
    /// loaded: how many there are, and a few of them (the newest and the most liked).
    var commentTotal: Int?
    var previewComments: [Comment]?
    /// True once the whole thread has come. From then on the thread itself is what counts, so a comment that has
    /// just been added or deleted shows at once, without waiting for the server to refresh the preview.
    var commentsLoaded = false
    /// A shared moment: the friend asked to add their own photo of it.
    var partner: Person?
    /// Set on the friend's photo: the post it answers. The two are shown as one.
    var joint: String?
    /// The day, as 20261222, when the photo was taken for the moment of the day.
    var moment: Int?
    /// Until when the friend can add their photo.
    var jointDeadline: Date? { partner == nil ? nil : published?.addingTimeInterval(15 * 60) }
    var commentsCount: Int { commentsLoaded ? comments.count : max(comments.count, commentTotal ?? 0) }
    /// The comments a card shows: the whole thread once it is loaded, the preview from the post until then.
    var previewSource: [Comment] { commentsLoaded || !comments.isEmpty ? topLevelComments : (previewComments ?? []) }

    var topLevelComments: [Comment] { comments.filter { $0.parent == nil } }
    func replies(to comment: Comment) -> [Comment] { comments.filter { $0.parent == comment.id } }

    var likeCount: Int { likes + (likedBy?.count ?? 0) }
    func liked(by person: Person) -> Bool { likedBy?.contains(person) == true }
    func saved(by person: Person) -> Bool { savedBy?.contains(person) == true }
}

enum LibraryError: LocalizedError {
    case forbidden, incomplete, name, handle, duplicate, bio
    case handleLocked(Date), message

    var errorDescription: String? {
        switch self {
        case .forbidden: String(localized: "Brak dostępu do tego zdjęcia.")
        case .incomplete: String(localized: "Nie udało się zapisać ujęcia. Zrób zdjęcie ponownie.")
        case .name: String(localized: "Nazwa musi zawierać od 1 do 50 znaków.")
        case .handle: String(localized: "Użyj od 1 do 30 liter, cyfr, kropek lub znaków podkreślenia.")
        case .duplicate: String(localized: "Ta nazwa użytkownika jest już zajęta.")
        case .bio: String(localized: "Skróć biogram do 160 znaków.")
        case .message: String(localized: "Wiadomość może mieć do 2000 znaków.")
        case .handleLocked(let date):
            String(localized: "Nazwę użytkownika możesz zmienić raz na 30 dni. Następna zmiana będzie możliwa \(date.formatted(date: .long, time: .omitted)).")
        }
    }
}

// One directed key per pair. Invitations are mirrored.
private struct Link: Hashable {
    let from: Person
    let to: Person
    var reversed: Link { Link(from: to, to: from) }
}

/// A read-only projection of the signed-in user's Firestore data.
struct Library {
    let viewer: Person
    private(set) var posts: [Post]
    private var profiles: [Person: ProfileData] = [:]
    private var relationships: [Link: Relation] = [:]
    /// Friendships the other side has not confirmed yet give no film access.
    private var excluded: Set<Link> = []

    /// People the viewer blocked. Their posts and comments are left out of every list.
    private(set) var blocked: Set<Person> = []

    init(viewer: Person, profiles: [Person: ProfileData], posts: [Post],
         edges: [Person: Relation], allowedBy: Set<Person>, blocked: Set<Person> = []) {
        self.viewer = viewer
        self.profiles = profiles
        self.blocked = blocked
        self.posts = posts.filter { !blocked.contains($0.author) }.map { item in
            var post = item
            post.comments = item.comments.filter { !blocked.contains($0.author) }
            post.previewComments = item.previewComments?.filter { !blocked.contains($0.author) }
            return post
        }
        for (person, state) in edges where person != viewer {
            connect(state, to: person)
            if !allowedBy.contains(person) { excluded.insert(Link(from: person, to: viewer)) }
        }
    }

    func isBlocked(_ person: Person) -> Bool { blocked.contains(person) }
    var blockedPeople: [Person] { blocked.sorted { profile($0).handle < profile($1).handle } }

    func profile(_ person: Person) -> ProfileData { profiles[person] ?? person.placeholderProfile }
    func post(_ id: String) -> Post? { posts.first { $0.id == id } }
    /// The friend's photo of a shared moment: the first one the asked person added.
    func answer(to post: Post) -> Post? {
        guard let partner = post.partner else { return nil }
        return posts.filter { $0.joint == post.id && $0.author == partner }
            .min { ($0.published ?? .distantFuture) < ($1.published ?? .distantFuture) }
    }

    /// The post that shows this one: for the friend's photo of a shared moment the post it belongs to.
    func root(of id: String) -> String {
        guard let joint = post(id)?.joint, let root = post(joint), answer(to: root)?.id == id else { return id }
        return joint
    }

    /// The posts of the feed: a shared moment is one post, not two.
    var feed: [Post] { posts.filter { $0.joint == nil || root(of: $0.id) == $0.id } }

    func relation(to person: Person) -> Relation { relationships[Link(from: viewer, to: person)] ?? .stranger }

    private mutating func connect(_ relation: Relation, to person: Person) {
        let link = Link(from: viewer, to: person)
        relationships[link] = relation
        relationships[link.reversed] = relation == .sent ? .incoming : (relation == .incoming ? .sent : relation)
    }

    func canViewFilm(of id: String) -> Bool {
        guard let post = post(id) else { return false }
        if viewer == post.author { return true }
        // Accepting an invitation unlocks the film for both sides; removing the friend locks it again.
        return relation(to: post.author) == .friend && !excluded.contains(Link(from: post.author, to: viewer))
    }
}
