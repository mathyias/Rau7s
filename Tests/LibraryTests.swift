import Foundation

@main
struct LibraryTests {
    static func main() {
        filmAccess()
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

    private static func state(as viewer: Person, edge status: Relation?, confirmed: Bool) -> Library {
        let other = viewer == reader ? author : reader
        var edges: [Person: Relation] = [:]
        if let status { edges[other] = status }
        return Library(viewer: viewer, profiles: [:], posts: [post], edges: edges,
                       allowedBy: confirmed ? [other] : [])
    }

    private static func filmAccess() {
        // Strangers and pending invitations see only the main photo.
        check(!state(as: reader, edge: nil, confirmed: false).canViewFilm(of: post.id))
        check(!state(as: reader, edge: .incoming, confirmed: true).canViewFilm(of: post.id))
        check(!state(as: reader, edge: .sent, confirmed: true).canViewFilm(of: post.id))
        // A friendship the author's side has not confirmed yet gives no access.
        check(!state(as: reader, edge: .friend, confirmed: false).canViewFilm(of: post.id))
        // Accepted on both sides: the film is open, with no per-post or per-friend switch.
        check(state(as: reader, edge: .friend, confirmed: true).canViewFilm(of: post.id))
        // The author always has the film, and unknown posts never do.
        check(state(as: author, edge: nil, confirmed: false).canViewFilm(of: post.id))
        check(!state(as: reader, edge: .friend, confirmed: true).canViewFilm(of: "missing"))
    }

    private static func profilesAndRelations() {
        let profile = ProfileData(name: "Ania", handle: "a.nia", bio: "", avatarPostID: nil)
        let library = Library(viewer: reader, profiles: [author: profile], posts: [post],
                              edges: [author: .incoming], allowedBy: [])
        check(library.viewer == reader && library.posts.count == 1)
        check(library.profile(author).handle == "a.nia")
        check(library.profile(Person(rawValue: "unknown")).handle == "…")
        check(library.relation(to: author) == .incoming)
        check(library.relation(to: Person(rawValue: "other")) == .stranger)
        // The other side of an invitation is mirrored.
        let sent = Library(viewer: reader, profiles: [:], posts: [], edges: [author: .sent], allowedBy: [])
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
    }

    private static func blocking() {
        var chatty = post
        chatty.comments = [Comment(author: author, text: "Hej"), Comment(author: reader, text: "Cześć")]
        let open = Library(viewer: reader, profiles: [:], posts: [chatty], edges: [:], allowedBy: [])
        check(open.posts.count == 1 && open.posts[0].comments.count == 2 && !open.isBlocked(author))
        let hidden = Library(viewer: reader, profiles: [:], posts: [chatty], edges: [:], allowedBy: [],
                             blocked: [author])
        check(hidden.posts.isEmpty && hidden.isBlocked(author) && hidden.blockedPeople == [author])
        let other = Person(rawValue: "user-003")
        let partial = Library(viewer: reader, profiles: [:], posts: [chatty], edges: [:], allowedBy: [],
                              blocked: [other])
        check(partial.posts.count == 1)
    }
}
