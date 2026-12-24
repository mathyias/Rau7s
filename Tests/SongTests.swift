import Foundation

@main
struct SongTests {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "RAU7S/Music/songs.json"))
        let songs = try JSONDecoder().decode([Song].self, from: data)
        precondition(songs.count >= 80 && Set(songs.map(\.id)).count == songs.count)
        for song in songs {
            precondition(FileManager.default.fileExists(atPath: "RAU7S/Music/\(song.id).m4a"), song.id)
            precondition(song.id.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) } && song.id.count <= 40)
            precondition(song.clamped(song.start) == song.start && (song.lines.isEmpty || !song.lines(from: song.start).isEmpty), song.id)
            precondition(Song.kinds.contains(song.mood) && ["CC BY 4.0", "CC BY 3.0", "CC0"].contains(song.license), song.id)
            precondition(song.length >= Song.clip && song.levels.count <= Int(song.length) + 1, song.id)
            precondition(song.lines.map(\.at) == song.lines.map(\.at).sorted())
        }
        precondition(Song.kinds.allSatisfy { kind in songs.contains { $0.mood == kind } })
        let song = Song(id: "a", title: "Tytuł", artist: "Ktoś", mood: "calm", link: "", license: "CC0", length: 40, start: 5, levels: [],
                        lines: [SongLine(at: 4, text: "raz"), SongLine(at: 10, text: ""), SongLine(at: 12, text: "dwa"),
                                SongLine(at: 30, text: "trzy")])
        precondition(song.line(at: 3) == nil && song.line(at: 6)?.text == "raz")
        precondition(song.line(at: 11) == nil && song.line(at: 12)?.text == "dwa")
        precondition(song.lines(from: 5).map(\.text) == ["raz", "dwa"])
        precondition(song.clamped(-3) == 0 && song.clamped(99) == 25 && song.clamped(.nan) == 5)
        precondition(song.matches("TYTUŁ") && song.matches("DWA") && song.matches(" ") && !song.matches("xyz"))
        print("Song tests passed")
    }
}
