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
    /// A private account: only friends see its posts.
    var isPrivate = false
    /// Who may see the list of friends: "everyone", "friends" or "nobody".
    var friendsPolicy = "friends"
    /// Checked by us ("yes") or our own account ("official"). Only the server writes it.
    var verified: String?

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

/// A moving picture of KLIPY in a message or a comment. Only its address is kept; the picture stays with them.
struct Gif: Codable, Equatable {
    let slug: String
    let url: String
    let width: Int
    let height: Int
    var sticker = false

    /// Nothing is loaded from anywhere else, whatever a message says.
    var address: URL? {
        guard let url = URL(string: url), url.scheme == "https", let host = url.host,
              host.hasPrefix("static"), host.hasSuffix(".klipy.com") else { return nil }
        return url
    }

    /// What stands for it in lists and notifications.
    static let word = "GIF"

    var fields: [String: Any] { ["slug": slug, "url": url, "w": width, "h": height] }

    init(slug: String, url: String, width: Int, height: Int, sticker: Bool = false) {
        self.slug = slug
        self.url = url
        self.width = width
        self.height = height
        self.sticker = sticker
    }

    init?(_ data: Any?) {
        guard let data = data as? [String: Any], let slug = data["slug"] as? String, let url = data["url"] as? String,
              let width = data["w"] as? Int, let height = data["h"] as? Int, width > 0, height > 0 else { return nil }
        self.init(slug: slug, url: url, width: width, height: height)
        if address == nil { return nil }
    }
}

struct Comment: Codable, Identifiable, Equatable {
    var id = UUID()
    let author: Person
    let text: String
    /// Set on a reply; it points at a top-level comment (replies do not nest).
    var parent: UUID?
    var created: Date?
    var likedBy: Set<Person>?
    /// The likes the server has counted, without those named in `likedBy`.
    var likes: Int?
    var gif: Gif?

    var likeCount: Int { (likedBy?.count ?? 0) + (likes ?? 0) }
    func liked(by person: Person) -> Bool { likedBy?.contains(person) == true }
}

/// The song of a post: which one, where its fifteen seconds begin, and whether its words run over the photo.
struct PostMusic: Codable, Equatable, Sendable {
    var song: String
    var start: Double
    var words = true
    /// What to write about a song that comes from Audius and not with the app.
    var track: OnlineTrack?
    /// The same for a sound that somebody added.
    var sound: PersonSound?
    /// The same for a song of Apple's catalogue.
    var apple: AppleTrack?
    /// Where on the picture the words run, as parts of its width and height.
    var x = 0.5
    var y = 0.62
    var style = WordStyle.line
    /// In which letters they are written (Lettering, by its place), and how much larger or smaller than usual. A copy kept
    /// on the phone from before has neither.
    var font: Int?
    var size: Double?
    static let sizes = 0.5...2.2
    var grown: Double { min(Self.sizes.upperBound, max(Self.sizes.lowerBound, size ?? 1)) }
    /// How many seconds of the song go round.
    var span = 15.0
    var place = WordPlace.free
    /// Where each line goes so as not to lie on the person, when `place` says so.
    var spots: [WordSpot] = []

    /// The place of the line that begins so many seconds after the start of the fragment.
    func spot(at time: Double) -> WordSpot? {
        guard place == .avoid else { return nil }
        return spots.last { $0.at <= time + 0.2 } ?? spots.first
    }
}

/// Whether the words stand where they were put, go round the person, or behind them. The last is only for films.
enum WordPlace: Int, Codable, Sendable { case free, avoid, behind }

/// Where a line of a song stands and how large it is, as parts of the picture.
struct WordSpot: Codable, Equatable, Sendable {
    /// Seconds from the start of the fragment.
    var at: Double
    var x: Double
    var y: Double
    var scale: Double
    var width: Double

    static func pack(_ spots: [WordSpot]) -> String {
        spots.prefix(70).map { spot in
            [spot.at, spot.x, spot.y, spot.scale, spot.width]
                .map { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) }.joined(separator: " ")
        }.joined(separator: "\n")
    }

    static func read(_ text: String) -> [WordSpot] {
        text.split(separator: "\n").prefix(70).compactMap { row in
            let parts = row.split(separator: " ").compactMap { Double($0) }.filter(\.isFinite)
            guard parts.count == 5 else { return nil }
            return WordSpot(at: max(0, parts[0]), x: min(1, max(0, parts[1])), y: min(1, max(0, parts[2])),
                            scale: min(2, max(0.4, parts[3])), width: min(1, max(0.2, parts[4])))
        }
    }
}

/// How the words of a song look on the picture.
enum WordStyle: Int, Codable, CaseIterable, Sendable {
    case line, karaoke, plate
    /// A few words at a time, large and small, which come and go with the voice.
    case beat
    /// Letter after letter, word after word, and one large word at a time.
    case typed, rise, single

    /// As they are offered.
    static let offered: [WordStyle] = [.beat, .line, .rise, .single, .typed, .karaoke, .plate]
}

/// A song of Apple's catalogue: its open preview, half a minute long, and the words of the fragment.
struct AppleTrack: Codable, Equatable, Sendable {
    var title: String
    var artist: String
    /// Where the preview is.
    var preview: String
    /// The picture of its album.
    var cover: String?
    /// The words of the fragment with their times in the preview (SongLine.pack).
    var lyrics = ""
    /// At which second of the whole song the preview begins. Apple does not say.
    var shift: Double?
    /// How long the whole song is, when it is known. Not kept with the post.
    var whole: Double?
    /// The words were set by ear: worth remembering for others. Not kept with the post.
    var heard = false
}

struct PersonSound: Codable, Equatable, Sendable {
    var title: String
    /// The nick of its author, as it was then.
    var artist: String
    var owner: String
    /// In seconds.
    var length: Double
}

/// A song kept by Audius, as the post remembers it.
struct OnlineTrack: Codable, Equatable, Sendable {
    var title: String
    var artist: String
    /// Its page there, as a path: "/artist/song".
    var link: String
    /// In seconds.
    var length: Double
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
    /// One of the counted hearts is the author's own: it shows, but does not help the post to a place.
    var authorLiked = false
    /// On the first post of a trend: how many posts are in it, how much is going on and who leads, as the server counts.
    var trendCount: Int?
    var trendHeat: Int?
    var trendLeader: String?
    /// New posts carry a small preview file next to the full photo; older posts only have the full one.
    var hasThumb = false
    /// Posts from the time of the recordings have one in Storage; it goes when they are deleted.
    var hasLive = false
    var music: PostMusic?
    var film: PostFilm?
    /// The name of a place its author has put on it.
    var place: String?
    /// What the post document says about its talk, so that a card has something to show before its comments are
    /// loaded: how many there are, and a few of them (the newest and the most liked).
    var commentTotal: Int?
    var previewComments: [Comment]?
    /// True once the whole thread has come. From then on the thread itself is what counts, so a comment that has
    /// just been added or deleted shows at once, without waiting for the server to refresh the preview.
    var commentsLoaded = false
    /// Set on an answer to somebody's post: the post it challenges. The two are then a trend, and so is everything that
    /// is thrown in after them. It always names the first post, never another answer.
    var challenge: String?
    /// Only the friends of its author can see it. Such a post takes no part in a trend.
    var friendsOnly = false
    /// A Drop only for those friends the author picked out as favourites.
    var favouritesOnly = false
    /// Its author has closed the conversation: the comments stay, and nobody adds another.
    var closed = false
    /// A Drop: it lasts a day and lies in a place of its own.
    var isDrop = false
    /// How many people other than the author have written under the post, as the server counts them.
    var talkers: Int?
    /// Posts from before the recordings were given up have files to delete along with them.
    var hasFrames = false
    /// The thread is long and only its latest part is here: the server's numbers are then the true ones.
    var moreComments = false
    private var wholeThread: Bool { commentsLoaded && !moreComments }
    var commentsCount: Int { wholeThread ? comments.count : max(comments.count, commentTotal ?? 0) }
    /// The comments a card shows: the whole thread once it is loaded, the preview from the post until then.
    var previewSource: [Comment] { commentsLoaded || !comments.isEmpty ? topLevelComments : (previewComments ?? []) }

    static let dropLife: TimeInterval = 24 * 3600
    /// How much of its day a Drop still has, from 1 down to 0.
    func remaining(now: Date = Date()) -> Double {
        guard let published else { return 1 }
        return min(1, max(0, 1 - now.timeIntervalSince(published) / Self.dropLife))
    }

    var topLevelComments: [Comment] { comments.filter { $0.parent == nil } }
    func replies(to comment: Comment) -> [Comment] { comments.filter { $0.parent == comment.id } }

    var likeCount: Int { likes + (likedBy?.count ?? 0) }
    func liked(by person: Person) -> Bool { likedBy?.contains(person) == true }
    func saved(by person: Person) -> Bool { savedBy?.contains(person) == true }

    /// What decides the place in a trend: every other person counts once for a heart and once for writing something.
    var score: Int {
        let hearts = (likedBy ?? []).subtracting([author]).count + likes - (authorLiked ? 1 : 0)
        let writers = wholeThread ? Set(comments.map(\.author)).subtracting([author]).count : 0
        return hearts + (wholeThread ? writers : talkers ?? 0)
    }

    /// The better one stands first; of two equal ones the one that was there first.
    static func ranks(_ a: Post, before b: Post) -> Bool {
        if a.score != b.score { return a.score > b.score }
        let (x, y) = (a.published ?? .distantFuture, b.published ?? .distantFuture)
        return x == y ? a.id < b.id : x < y
    }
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
        case .duplicate: String(localized: "Ten nick jest już zajęty.")
        case .bio: String(localized: "Skróć biogram do 160 znaków.")
        case .message: String(localized: "Wiadomość może mieć do 2000 znaków.")
        case .handleLocked(let date):
            String(localized: "Nick możesz zmienić raz na 30 dni. Następna zmiana będzie możliwa \(date.formatted(date: .long, time: .omitted)).")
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
    /// Everything that has been dropped within a day and is open to the viewer, the oldest of a person first.
    var drops: [Person: [Post]] = [:]
    /// First posts of trends that are on their way. Until one is here its answers are no pages of the feed: each would be a
    /// page of its own, and all of them would fall into one as soon as it has come, under the finger of the viewer.
    var awaited: Set<String> = []
    /// Friends the viewer has picked out. They alone see the Drops meant for favourites.
    var favourites: Set<Person> = []
    private var places: [String: Int] = [:]
    /// Everything that hangs together, by the first post, best first. An ordinary post is alone in its group.
    private var groups: [String: [Post]] = [:]
    private var profiles: [Person: ProfileData] = [:]
    private var relationships: [Link: Relation] = [:]
    /// People the viewer blocked. Their posts and comments are left out of every list.
    private(set) var blocked: Set<Person> = []

    init(viewer: Person, profiles: [Person: ProfileData], posts: [Post],
         edges: [Person: Relation], blocked: Set<Person> = []) {
        self.viewer = viewer
        self.profiles = profiles
        self.blocked = blocked
        self.posts = posts.filter { !blocked.contains($0.author) }.map { item in
            var post = item
            post.comments = item.comments.filter { !blocked.contains($0.author) }
            post.previewComments = item.previewComments?.filter { !blocked.contains($0.author) }
            return post
        }
        for (place, post) in self.posts.enumerated() { places[post.id] = place }
        groups = Dictionary(grouping: self.posts) { root(of: $0.id) }.mapValues { $0.sorted(by: Post.ranks) }
        for (person, state) in edges where person != viewer {
            connect(state, to: person)
        }
    }

    func isBlocked(_ person: Person) -> Bool { blocked.contains(person) }
    var blockedPeople: [Person] { blocked.sorted { profile($0).handle < profile($1).handle } }

    func knows(_ person: Person) -> Bool { profiles[person] != nil }
    func profile(_ person: Person) -> ProfileData { profiles[person] ?? person.placeholderProfile }
    func post(_ id: String) -> Post? { places[id].map { posts[$0] } }
    /// The post a trend began with. A post that challenges nobody, or one whose first post is gone, stands for itself.
    func root(of id: String) -> String {
        guard let own = post(id), !own.friendsOnly, let first = own.challenge, let start = post(first), !start.friendsOnly else { return id }
        return first
    }

    /// The posts of one trend, the leader first.
    func trend(of id: String) -> [Post] { groups[root(of: id)] ?? [] }

    /// The feed has one page for every post nobody has challenged and one for every trend, which comes up again with
    /// every new answer.
    var feed: [Post] {
        let roots: [Post] = posts.filter { (post: Post) -> Bool in
            if let first = post.challenge, awaited.contains(first), self.post(first) == nil { return false }
            return root(of: post.id) == post.id
        }
        let times: [String: Date] = Dictionary(uniqueKeysWithValues: roots.map { ($0.id, newest(in: $0.id)) })
        return roots.sorted { (a: Post, b: Post) -> Bool in
            let x: Date = times[a.id] ?? .distantPast, y: Date = times[b.id] ?? .distantPast
            return x > y
        }
    }

    /// The first posts of all trends, the one with the most going on first.
    var trends: [Post] {
        let roots: [Post] = posts.filter { (post: Post) -> Bool in
            guard let group = groups[post.id] else { return false }
            return group.count > 1 || (post.trendCount ?? 0) > 1
        }
        return roots.sorted { (a: Post, b: Post) -> Bool in
            let x: Int = heat(a.id), y: Int = heat(b.id)
            if x != y { return x > y }
            let first: Date = a.published ?? .distantPast, second: Date = b.published ?? .distantPast
            return first > second
        }
    }

    private func newest(in id: String) -> Date { groups[id]?.compactMap(\.published).max() ?? .distantPast }
    private func heat(_ id: String) -> Int {
        if let known = post(id)?.trendHeat { return known }
        var sum = 0
        for post in groups[id] ?? [] { sum += post.score + 2 }
        return sum
    }

    func relation(to person: Person) -> Relation { relationships[Link(from: viewer, to: person)] ?? .stranger }

    private mutating func connect(_ relation: Relation, to person: Person) {
        let link = Link(from: viewer, to: person)
        relationships[link] = relation
        relationships[link.reversed] = relation == .sent ? .incoming : (relation == .incoming ? .sent : relation)
    }
}

/// What somebody says about themselves: a short text of a few lines.
enum Bio {
    static let most = 160
    /// From here on it is worth saying how much is left.
    static let near = 130
    static let lines = 4

    /// Counted as the server counts, or more strictly: an emoji can take several places.
    static func size(_ text: String) -> Int { text.utf16.count }

    /// The text as it may be kept. Lines over the limit are joined to the last one, so nothing typed is lost to a break.
    static func fitted(_ text: String) -> String {
        var parts = text.components(separatedBy: "\n")
        if parts.count > lines { parts = Array(parts.prefix(lines - 1)) + [parts.dropFirst(lines - 1).joined(separator: " ")] }
        var result = parts.joined(separator: "\n")
        while size(result) > most { result.removeLast() }
        return result
    }
}
