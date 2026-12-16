import Foundation

@main
struct LibraryTests {
    private static let frames = (0...4).map { Data([UInt8($0)]) }
    private static let publicImage = Data([90])
    private static let files = FileManager.default

    static func main() throws {
        for test in [migration, profiles, invitationsAndAccess, reactions, editing, invalidData] {
            let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? files.removeItem(at: root) }
            try test(PhotoDisk(root: root))
        }
        try cloudProjection()
        print("LibraryTests passed")
    }

    private static func cloudProjection() throws {
        let author = Person(rawValue: "user-001")
        let reader = Person(rawValue: "user-002")
        let post = Post(id: UUID().uuidString, author: author, caption: "Kadr", sample: nil)
        let profile = ProfileData(name: "Ania", handle: "a.nia", bio: "", avatarPostID: nil)
        func state(_ status: Relation, grant: Bool, privatePost: Bool = false) -> Library {
            var value = post
            value.privateFilm = privatePost
            return Library(viewer: reader, profiles: [author: profile], posts: [value],
                           edges: [author: status], sharing: [], allowedBy: grant ? [author] : [])
        }
        check(!state(.incoming, grant: true).canViewFilm(of: post.id))
        check(!state(.sent, grant: true).canViewFilm(of: post.id))
        check(!state(.friend, grant: false).canViewFilm(of: post.id))
        check(!state(.friend, grant: true, privatePost: true).canViewFilm(of: post.id))
        let open = state(.friend, grant: true)
        check(open.canViewFilm(of: post.id) && !open.sharesFilm(with: author))
        check(open.posts.count == 1 && open.viewer == reader && open.profile(author).handle == "a.nia")
        check(try Library.decode(JSONEncoder().encode(open)).viewer == reader)
        let name = normalizedHandle(" @A.nia_27 ")
        check(name == "a.nia_27" && validCloudHandle(name))
        for bad in ["", ".", "..", "a/b", "__admin__", "A!", String(repeating: "a", count: 31)] {
            check(!validCloudHandle(bad))
        }
    }

    private static func check(_ condition: Bool, file: StaticString = #file, line: UInt = #line) {
        precondition(condition, "Unexpected library state", file: file, line: line)
    }

    private static func expect(_ error: LibraryError, file: StaticString = #file, line: UInt = #line,
                               _ action: () throws -> Void) throws {
        do {
            try action()
            preconditionFailure("Expected \(error)", file: file, line: line)
        } catch let actual as LibraryError {
            check(actual == error, file: file, line: line)
        }
    }

    private static func reload(_ state: Library, on disk: PhotoDisk) throws -> Library {
        try disk.write(state)
        return try disk.read()
    }

    private static func checkPhotos(_ id: String, on disk: PhotoDisk, in state: Library,
                                    expected: Data = publicImage) throws {
        let photo = disk.photo(for: state.post(id)!)!
        let originals = disk.originals(for: id, in: state)
        let film = disk.film(for: id, in: state)
        check(!originals.contains(photo) && !film.contains(photo))
        check(try Data(contentsOf: photo) == expected)
        let owner = state.post(id)?.author == state.viewer
        check(try originals.map { try Data(contentsOf: $0) } == (owner ? frames : []))
        check(try film.map { try Data(contentsOf: $0) } == [frames[0], frames[1], frames[3], frames[4]])
    }

    private static func migration(_ disk: PhotoDisk) throws {
        // JSONEncoder output from the actual build-1 Library at 094c4ea, reflowed for readability.
        let legacy = """
        {"posts":[
          {"author":"me","caption":"Kadr z pierwszej wersji","comments":[],
           "id":"F0CD2D71-D09B-464B-9078-78C264A8527F","liked":true,"likes":0},
          {"author":"leo","caption":"Ostatni pociąg już odjechał. Został nam taniec.","comments":[
             {"author":"iga","id":"1F391F0C-2545-4EC7-B0B3-58EBFFE7F9B1","text":"Te światła! Jak kadr z filmu."},
             {"author":"max","id":"57D0639D-AFF2-4F13-9786-EF0D5944DDE8","text":"Wracamy tam w piątek?"},
             {"author":"me","id":"187B88B8-9609-4C2F-A7FD-B71B171DA70A","text":"Nadal tutaj!"}],
           "id":"night","liked":true,"likes":128,"sample":"night"},
          {"author":"iga","caption":"Pięć minut różowego nieba nad Dolomitami.","comments":[
             {"author":"leo","id":"1FDE94B7-4657-4955-850A-FB092377C0E9","text":"Dobrze było czekać do zachodu."}],
           "id":"ridge","liked":false,"likes":76,"sample":"ridge"},
          {"author":"max","caption":"Wzdłuż oceanu, bez planu. California 1.","comments":[],
           "id":"coast","liked":false,"likes":54,"sample":"coast"}],
         "relations":["iga","stranger","leo","friend","max","sent"]}
        """
        let id = "F0CD2D71-D09B-464B-9078-78C264A8527F"
        let folder = disk.root.appendingPathComponent(id)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(legacy.utf8).write(to: disk.root.appendingPathComponent("library.json"))
        try publicImage.write(to: folder.appendingPathComponent("public.jpg"))
        for (i, data) in frames.enumerated() {
            try data.write(to: folder.appendingPathComponent("frame\(i).jpg"))
        }

        var state = try disk.read()
        check(state.version == 2 && state.viewer == .me)
        check(state.posts.map(\.id) == [id, "night", "ridge", "coast"])
        check(state.posts.map(\.likeCount) == [1, 129, 76, 54])
        check(state.post("night")?.comments.last?.text == "Nadal tutaj!")
        check(state.post("night")?.liked(by: .me) == true && state.post("night")?.liked(by: .leo) == false)
        check(state.relation(to: .max) == .sent && state.relation(to: .iga) == .stranger)
        check(state.canViewFilm(of: "night") && !state.canViewFilm(of: "ridge"))
        try checkPhotos(id, on: disk, in: state)
        state.switchAccount(to: .max)
        check(state.relation(to: .me) == .incoming && !state.canViewFilm(of: id))
        state.switchAccount(to: .leo)
        state = try reload(state, on: disk)
        check(state.viewer == .leo && state.relation(to: .me) == .friend)
        check(state.post(id)?.liked(by: .me) == true && state.post(id)?.liked(by: .leo) == false)
        try checkPhotos(id, on: disk, in: state)
    }

    private static func profiles(_ disk: PhotoDisk) throws {
        var state = Library()
        try state.editProfile(name: "  Mira  ", handle: " @Mira_7.0 ", bio: "  Spacer\n", avatarPostID: nil)
        try expect(.name) { try state.editProfile(name: "  ", handle: "m", bio: "", avatarPostID: nil) }
        try expect(.name) { try state.editProfile(name: "A\nB", handle: "m", bio: "", avatarPostID: nil) }
        try expect(.name) {
            try state.editProfile(name: String(repeating: "A", count: 51), handle: "m", bio: "", avatarPostID: nil)
        }
        for handle in ["@", "a b", "@@mira", "x/y", String(repeating: "a", count: 31)] {
            try expect(.handle) { try state.editProfile(name: "M", handle: handle, bio: "", avatarPostID: nil) }
        }
        try expect(.duplicate) {
            try state.editProfile(name: "M", handle: "@LeoInMotion", bio: "", avatarPostID: nil)
        }
        try expect(.bio) {
            try state.editProfile(name: "M", handle: "m", bio: String(repeating: "x", count: 161), avatarPostID: nil)
        }
        for avatar in ["night", "unknown"] {
            try expect(.forbidden) { try state.editProfile(name: "M", handle: "m", bio: "", avatarPostID: avatar) }
        }
        state.switchAccount(to: .leo)
        try expect(.duplicate) { try state.editProfile(name: "L", handle: "MIRA_7.0", bio: "", avatarPostID: nil) }
        try state.editProfile(name: "L", handle: "leoinmotion", bio: "", avatarPostID: "night")
        state = try reload(state, on: disk)
        let mine = state.profile(.me)
        check(mine.name == "Mira" && mine.handle == "mira_7.0" && mine.bio == "Spacer" && mine.avatarPostID == nil)
        check(state.profile(.leo).name == "L" && state.profile(.leo).avatarPostID == "night")
    }

    private static func invitationsAndAccess(_ disk: PhotoDisk) throws {
        var state = try disk.publish(main: publicImage, film: frames, caption: "Pierwszy", privateFilm: true, into: Library())
        let id = state.posts[0].id
        state = try reload(state, on: disk)
        check(state.canViewFilm(of: id))
        state.switchAccount(to: .iga)
        check(state.relation(to: .me) == .friend && disk.film(for: id, in: state).isEmpty)
        state.switchAccount(to: .me)
        state.setFilmPrivate(false, on: id)
        state.setRelation(.sent, to: .me)
        check(state.relation(to: .me) == .stranger)
        state.setRelation(.friend, to: .max)
        check(state.relation(to: .max) == .stranger)
        state.setRelation(.sent, to: .max)
        state.setRelation(.friend, to: .max) // cannot accept an outgoing invitation
        check(state.relation(to: .max) == .sent && !state.canViewFilm(of: "coast"))
        state.setRelation(.stranger, to: .max)
        state.switchAccount(to: .max)
        check(state.relation(to: .me) == .stranger && disk.film(for: id, in: state).isEmpty)
        check(disk.originals(for: id, in: state).isEmpty)
        check(try Data(contentsOf: disk.photo(for: state.post(id)!)!) == publicImage)
        state.setRelation(.sent, to: .me)
        state.switchAccount(to: .me)
        state = try reload(state, on: disk)
        check(state.relation(to: .max) == .incoming)
        state.setRelation(.stranger, to: .max) // decline
        state.setRelation(.sent, to: .max)
        state.switchAccount(to: .max)
        check(state.relation(to: .me) == .incoming && !state.canViewFilm(of: id))
        state.setRelation(.friend, to: .me)
        state.setFilmPrivate(true, on: id) // only the owner may change this
        try checkPhotos(id, on: disk, in: state)

        state.switchAccount(to: .me)
        check(state.sharesFilm(with: .max) && state.canViewFilm(of: "coast"))
        state.shareFilm(false, with: .max)
        check(!state.sharesFilm(with: .max) && state.canViewFilm(of: "coast"))
        state.switchAccount(to: .max)
        state = try reload(state, on: disk)
        check(state.sharesFilm(with: .me) && disk.film(for: id, in: state).isEmpty)
        state.switchAccount(to: .iga)
        try checkPhotos(id, on: disk, in: state) // exclusion applies only to Max
        state.switchAccount(to: .me)
        state.shareFilm(true, with: .max)
        state = try disk.publish(main: publicImage, film: frames, caption: "Drugi", into: state)
        let second = state.posts[0].id
        state.setFilmPrivate(true, on: id)
        try checkPhotos(id, on: disk, in: state)
        state.switchAccount(to: .max)
        state = try reload(state, on: disk)
        state.setFilmPrivate(false, on: id)
        check(disk.film(for: id, in: state).isEmpty && !state.canViewFilm(of: id))
        try checkPhotos(second, on: disk, in: state)
        state.switchAccount(to: .me)
        state.setFilmPrivate(false, on: id)
        state.switchAccount(to: .max)
        try checkPhotos(id, on: disk, in: state)
        state.setRelation(.stranger, to: .me)
        check(disk.film(for: id, in: state).isEmpty)
        state.switchAccount(to: .me)
        check(!state.canViewFilm(of: "coast") && state.relation(to: .max) == .stranger)
        state.setRelation(.sent, to: .max)
        state.switchAccount(to: .max)
        check(disk.film(for: id, in: state).isEmpty)
        state.setRelation(.friend, to: .me)
        state = try reload(state, on: disk)
        try checkPhotos(id, on: disk, in: state)
    }

    private static func reactions(_ disk: PhotoDisk) throws {
        var state = Library()
        state.toggleLike("night")
        state.toggleSave("night")
        state.comment(" \n ", on: "night")
        state.comment("  Test ", on: "night")
        let myComment = state.post("night")!.comments.last!
        check(myComment.author == .me && myComment.text == "Test")
        state.switchAccount(to: .max)
        state.removeComment(myComment.id, on: "night")
        state.toggleLike("night")
        state.toggleSave("night")
        state.comment("Drugi", on: "night")
        state = try reload(state, on: disk)
        let post = state.post("night")!
        check(post.likeCount == 130 && post.liked(by: .me) && post.liked(by: .max))
        check(post.saved(by: .me) && post.saved(by: .max) && !post.saved(by: .leo))
        check(post.comments.count == 4 && post.comments[2].id == myComment.id && post.comments[3].author == .max)
        state.removeComment(post.comments[3].id, on: "night")
        state.toggleLike("night")
        state.toggleSave("night")
        state.switchAccount(to: .leo)
        state.removeComment(myComment.id, on: "night")
        let saved = try reload(state, on: disk).post("night")!
        check(saved.likeCount == 129 && !saved.liked(by: .max) && saved.liked(by: .me))
        check(saved.saved(by: .me) && !saved.saved(by: .max) && saved.comments.count == 2)
    }

    private static func editing(_ disk: PhotoDisk) throws {
        var state = Library()
        state.switchAccount(to: .leo)
        state = try disk.publish(main: publicImage, film: frames, caption: "  Witaj! ", into: state)
        let post = state.posts[0]
        check(post.author == .leo && post.caption == "Witaj!" && post.sample == nil && post.published != nil)
        let id = post.id
        let first = disk.photo(for: post)!
        try state.editProfile(name: "Leo", handle: "leo", bio: "", avatarPostID: id)
        state.switchAccount(to: .me)
        state.comment("Hej", on: id)
        state.toggleLike(id)
        state.toggleSave(id)
        try expect(.forbidden) { _ = try disk.edit(id, main: Data([1]), caption: "", in: state) }
        try expect(.forbidden) { _ = try disk.delete(id, in: state) }
        state.switchAccount(to: .leo)
        try expect(.incomplete) { _ = try disk.edit(id, main: Data(), caption: "", in: state) }
        try checkPhotos(id, on: disk, in: state)
        state = try disk.edit(id, main: Data([91]), caption: "B", in: state)
        let revised = disk.photo(for: state.post(id)!)!
        check(revised != first && !files.fileExists(atPath: first.path))
        state = try disk.edit(id, main: nil, caption: " C ", in: state)
        check(state.post(id)?.caption == "C" && disk.photo(for: state.post(id)!) == revised)
        try checkPhotos(id, on: disk, in: state, expected: Data([91]))
        _ = try disk.edit(id, main: Data([92]), caption: "D", in: state)
        state = try disk.read()
        let edited = state.post(id)!
        check(!files.fileExists(atPath: revised.path) && edited.caption == "D")
        check(edited.likeCount == 1 && edited.saved(by: .me) && edited.comments.map(\.text) == ["Hej"])
        check(state.profile(.leo).avatarPostID == id)
        try checkPhotos(id, on: disk, in: state, expected: Data([92]))
        _ = try disk.delete(id, in: state)
        state = try disk.read()
        check(state.profile(.leo).avatarPostID == nil && state.post(id) == nil)
        check(!files.fileExists(atPath: first.deletingLastPathComponent().path))
        check(!state.canViewFilm(of: id) && disk.originals(for: id, in: state).isEmpty)

        // Sample edits must stay in the library, without rewriting the signed app bundle.
        state = try disk.edit("night", main: Data([93]), caption: "Zmiana", in: state)
        let sample = disk.photo(for: state.post("night")!)!
        check(try Data(contentsOf: sample) == Data([93]))
        for post in state.posts {
            state.switchAccount(to: post.author)
            state = try disk.delete(post.id, in: state)
        }
        check(try disk.read().posts.isEmpty)
        check(!files.fileExists(atPath: sample.path))
    }

    private static func invalidData(_ disk: PhotoDisk) throws {
        let invalidTakes: [(Data, [Data])] = [
            (Data(), frames), (publicImage, Array(frames.prefix(4))),
            (publicImage, frames + [publicImage]), (publicImage, Array(frames.dropLast()) + [Data()])
        ]
        for (image, film) in invalidTakes {
            try expect(.incomplete) { _ = try disk.publish(main: image, film: film, caption: "", into: Library()) }
        }
        check(!files.fileExists(atPath: disk.root.path))
        try disk.write(Library())
        let index = disk.root.appendingPathComponent("library.json")
        let original = try JSONSerialization.jsonObject(with: Data(contentsOf: index)) as! [String: Any]
        let posts = original["posts"] as! [[String: Any]]
        var invalid = posts[0]
        invalid["id"] = "../media"
        invalid["sample"] = nil
        for change in [["version": 999], ["posts": posts + [posts[0]]], ["posts": [invalid]]] as [[String: Any]] {
            let broken = original.merging(change) { _, value in value }
            try JSONSerialization.data(withJSONObject: broken).write(to: index)
            do {
                _ = try disk.read()
                preconditionFailure("Corrupt index accepted")
            } catch let error as CocoaError {
                check(error.code == .fileReadCorruptFile)
            }
        }
    }
}
