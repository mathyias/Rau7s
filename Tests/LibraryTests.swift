import Foundation

@main
struct LibraryTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let disk = PhotoDisk(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        var state = try disk.read()
        let example = state.posts[0]
        precondition(!state.canViewFilm(of: example, preview: nil))
        precondition(state.canViewFilm(of: example, preview: true))
        precondition(state.relation(to: example.author) == .incoming)
        state.setRelation(.friend, to: example.author)
        precondition(state.canViewFilm(of: example, preview: nil))
        precondition(!state.canViewFilm(of: example, preview: false))
        state.setRelation(.stranger, to: example.author)
        state.setRelation(.sent, to: example.author)
        state.setRelation(.friend, to: example.author)
        precondition(!state.canViewFilm(of: example, preview: nil))
        precondition(state.relation(to: example.author) == .sent)

        let film = (0...4).map { Data([UInt8($0)]) }
        let edited = Data([99])
        do {
            _ = try disk.publish(main: edited, film: Array(film.prefix(4)), caption: "", into: state)
            preconditionFailure("Incomplete take accepted")
        } catch PhotoDisk.CaptureError.incomplete {
            precondition(!FileManager.default.fileExists(atPath: root.path))
        }
        let posted = try disk.publish(main: edited, film: film, caption: "  Witaj! ", into: state)
        let own = posted.posts[0]
        precondition(own.author == .me && own.caption == "Witaj!" && own.sample == nil)
        let publicURL = disk.photo(for: own)!
        let privateURLs = disk.film(for: own, in: posted, preview: nil)
        precondition(!privateURLs.contains(publicURL))
        let shared = try Data(contentsOf: publicURL)
        let originals = try privateURLs.map { try Data(contentsOf: $0) }
        precondition(shared == edited && originals == film)

        var loaded = try disk.read()
        precondition(loaded.posts.count == state.posts.count + 1)
        precondition(loaded.posts.first?.id == own.id)
        precondition(loaded.relation(to: example.author) == .sent)
        loaded.toggleLike(own.id)
        precondition(loaded.posts[0].likeCount == 1)
        loaded.toggleLike(own.id)
        loaded.comment(" \n ", on: own.id)
        loaded.comment("  Test ", on: own.id)
        try disk.write(loaded)
        let saved = try disk.read().posts[0]
        precondition(saved.likeCount == 0 && saved.comments.map(\.text) == ["Test"])
        print("LibraryTests passed")
    }
}
