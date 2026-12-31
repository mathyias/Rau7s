import Foundation

@main
struct LibraryTests {
    static func main() {
        precondition(suggestedHandle("Łukasz Żółć-Nowak") == "lukasz.zolc.nowak" && suggestedHandle("李 !") == "" && validCloudHandle(suggestedHandle("Ola 7")))
        trends()
        profilesAndRelations()
        handles()
        replies()
        settings()
        blocking()
        print("LibraryTests passed")
    }

    private static let author = Person(rawValue: "user-001")
    private static let reader = Person(rawValue: "user-002")
    private static let post = Post(id: UUID().uuidString, author: author, caption: "Kadr")

    /// A post by its place in time, with so many hearts, and the post it answers.
    private static func entry(_ name: String, by person: String, hearts: Int, at time: Double, answers: String? = nil) -> Post {
        var post = Post(id: name, author: Person(rawValue: person), caption: name)
        post.likedBy = Set((0..<hearts).map { Person(rawValue: "fan-\($0)") })
        post.published = Date(timeIntervalSince1970: time)
        post.challenge = answers
        return post
    }

    private static func trends() {
        var drop = entry("drop", by: "ania", hearts: 0, at: 1000)
        check(drop.remaining(now: Date(timeIntervalSince1970: 1000 + 6 * 3600)) == 0.75)
        check(drop.remaining(now: Date(timeIntervalSince1970: 1000 + 30 * 3600)) == 0)
        drop.published = nil
        check(drop.remaining() == 1)
        let first = entry("first", by: "ania", hearts: 1, at: 10)
        let alone = entry("alone", by: "ewa", hearts: 9, at: 20)
        let answer = entry("answer", by: "marek", hearts: 3, at: 30, answers: "first")
        let equal = entry("equal", by: "ola", hearts: 3, at: 40, answers: "first")
        let orphan = entry("orphan", by: "jan", hearts: 0, at: 5, answers: "gone")
        var library = Library(viewer: reader, profiles: [:], posts: [equal, answer, alone, first, orphan], edges: [:])
        // The best stands first, the earlier one of two equals before the other, from whichever post one asks.
        check(library.trend(of: "answer").map(\.id) == ["answer", "equal", "first"])
        check(library.root(of: "equal") == "first" && library.root(of: "alone") == "alone")
        // A post whose first post is gone goes on by itself, and one nobody answered is no trend.
        check(library.trend(of: "orphan").map(\.id) == ["orphan"])
        check(library.trends.map(\.id) == ["first"])
        // What only friends may see leaves the trend.
        var hidden = answer
        hidden.friendsOnly = true
        check(Library(viewer: reader, profiles: [:], posts: [equal, hidden, first], edges: [:]).trend(of: "first").map(\.id) == ["equal", "first"])
        // One page for a trend, and a new answer brings it up again.
        check(library.feed.map(\.id) == ["first", "alone", "orphan"])
        // An answer is no page of its own while the post it answers is on its way.
        let start = library.posts.compactMap(\.challenge).first { library.post($0) == nil }
        library.awaited = [start ?? ""]
        check(start != nil && library.feed.map(\.id) == ["first", "alone"])
        library.awaited = []
        // Nobody votes for themselves, and a person who writes a lot counts once.
        var own = first
        own.likedBy = [own.author]
        own.comments = [Comment(author: reader, text: "a"), Comment(author: reader, text: "b"), Comment(author: own.author, text: "c")]
        own.commentsLoaded = true
        check(own.score == 1)
        own.commentsLoaded = false
        own.talkers = 4
        check(own.score == 4)
        // Blocking the person who began it leaves the others with a trend of their own no longer.
        let blocked = Library(viewer: reader, profiles: [:], posts: [equal, answer, first], edges: [:], blocked: [first.author])
        check(blocked.trends.isEmpty && blocked.feed.count == 2)
    }

    private static func profilesAndRelations() {
        let profile = ProfileData(name: "Ania", handle: "a.nia", bio: "", avatarPostID: nil)
        let library = Library(viewer: reader, profiles: [author: profile], posts: [post],
                              edges: [author: .incoming])
        check(library.viewer == reader && library.posts.count == 1)
        check(library.profile(author).handle == "a.nia")
        check(library.profile(Person(rawValue: "unknown")).handle == "…")
        check(library.relation(to: author) == .incoming)
        check(library.relation(to: Person(rawValue: "other")) == .stranger)
        // The other side of an invitation is mirrored.
        let sent = Library(viewer: reader, profiles: [:], posts: [], edges: [author: .sent])
        check(sent.relation(to: author) == .sent)
        check(post.liked(by: reader) == false && post.likeCount == 0)
        var liked = post
        liked.likedBy = [reader]
        check(liked.liked(by: reader) && liked.likeCount == 1)
    }

    private static func handles() {
        check(normalizedHandle(" @A.nia_27 ") == "a.nia_27" && validCloudHandle("a.nia_27"))
        for bad in ["", ".", "..", "a/b", "__admin__", "A!", String(repeating: "a", count: 31)] {
            check(!validCloudHandle(bad))
        }
    }

    private static func check(_ condition: Bool, file: StaticString = #file, line: UInt = #line) {
        precondition(condition, "Unexpected library state", file: file, line: line)
    }

    private static func replies() {
        let first = Comment(author: author, text: "Pierwszy")
        let second = Comment(author: author, text: "Drugi")
        let reply = Comment(author: author, text: "Odpowiedź", parent: first.id)
        var thread = post
        thread.comments = [first, reply, second]
        check(thread.topLevelComments.map(\.id) == [first.id, second.id])
        check(thread.replies(to: first).map(\.id) == [reply.id])
        check(thread.replies(to: second).isEmpty)
    }

    private static func settings() {
        let now = Date()
        var profile = ProfileData(name: "Ania", handle: "a.nia", bio: "", avatarPostID: nil)
        check(profile.handleUnlocks(now: now) == nil)
        check(profile.acceptsInvites)
        profile.handleChanged = now.addingTimeInterval(-10 * 24 * 3600)
        let unlock = profile.handleUnlocks(now: now)
        check(unlock != nil && abs(unlock!.timeIntervalSince(now) - 20 * 24 * 3600) < 1)
        profile.handleChanged = now.addingTimeInterval(-31 * 24 * 3600)
        check(profile.handleUnlocks(now: now) == nil)
        profile.invites = "nobody"
        check(!profile.acceptsInvites)
        check(Bio.fitted("Hej\nTu ja") == "Hej\nTu ja")
        check(Bio.fitted(String(repeating: "a", count: 200)).count == Bio.most)
        check(Bio.fitted("1\n2\n3\n4\n5\n6") == "1\n2\n3\n4 5 6")
        check(Bio.size(Bio.fitted(String(repeating: "👩‍👩‍👧", count: 40))) <= Bio.most)
    }

    private static func blocking() {
        var chatty = post
        chatty.comments = [Comment(author: author, text: "Hej"), Comment(author: reader, text: "Cześć")]
        let open = Library(viewer: reader, profiles: [:], posts: [chatty], edges: [:])
        check(open.posts.count == 1 && open.posts[0].comments.count == 2 && !open.isBlocked(author))
        let hidden = Library(viewer: reader, profiles: [:], posts: [chatty], edges: [:],
                             blocked: [author])
        check(hidden.posts.isEmpty && hidden.isBlocked(author) && hidden.blockedPeople == [author])
        let other = Person(rawValue: "user-003")
        let partial = Library(viewer: reader, profiles: [:], posts: [chatty], edges: [:],
                              blocked: [other])
        check(partial.posts.count == 1)
    }
}
