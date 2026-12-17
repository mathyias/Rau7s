import Foundation

@main
struct LibraryTests {
    static func main() {
        filmAccess()
        profilesAndRelations()
        handles()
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

    func testRepliesGroupUnderTheirComment() {
        let first = Comment(author: Self.author, text: "Pierwszy")
        let second = Comment(author: Self.author, text: "Drugi")
        let reply = Comment(author: Self.author, text: "Odpowiedź", parent: first.id)
        var post = Self.post
        post.comments = [first, reply, second]
        XCTAssertEqual(post.topLevelComments.map(\.id), [first.id, second.id])
        XCTAssertEqual(post.replies(to: first).map(\.id), [reply.id])
        XCTAssertTrue(post.replies(to: second).isEmpty)
    }
}
