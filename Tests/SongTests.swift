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
        // What Audius answers.
        let item: [String: Any] = ["id": "Y5XAmJm", "title": " Paper Planes ", "duration": 213, "permalink": "/someone/paper-planes",
                                   "user": ["name": "Someone"], "is_streamable": true, "is_stream_gated": false,
                                   "remix_of": ["tracks": [Any]()], "license": "All rights reserved"]
        let online = Song(audius: item)
        precondition(online?.title == "Paper Planes" && online?.online == true && online?.start == 64)
        precondition(online?.link == "https://audius.co/someone/paper-planes" && !song.online)
        let refused: [[String: Any]] = [["title": "Hotline (Someone Remix)"], ["duration": 3600], ["is_stream_gated": true],
                                        ["license": "Attribution-NonCommercial CC BY-NC"], ["permalink": "//x.com"],
                                        ["is_streamable": false], ["id": "../x"], ["cover_original_artist": "Drake"],
                                        ["parental_warning_type": "Explicit"], ["remix_of": ["tracks": [["id": 1]]]],
                                        ["allowed_api_keys": ["a"]], ["user": ["name": ""]]]
        for change in refused {
            precondition(Song(audius: item.merging(change) { _, new in new }) == nil, "\(change)")
        }
        precondition(Song(audius: item.merging(["title": "Credit"]) { _, new in new }) != nil)
        print("Song tests passed")
    }
}
