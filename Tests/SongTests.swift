import Foundation

@main
struct SongTests {
    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "Trendy/Music/songs.json"))
        let songs = try JSONDecoder().decode([Song].self, from: data)
        precondition(songs.count >= 80 && Set(songs.map(\.id)).count == songs.count)
        for song in songs {
            precondition(FileManager.default.fileExists(atPath: "Trendy/Music/\(song.id).m4a"), song.id)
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
        precondition(song.lines(from: 5).map(\.text) == ["", "dwa"])
        precondition(song.clamped(-3) == 0 && song.clamped(99) == 25 && song.clamped(.nan) == 5 && song.clamped(99, span: 30) == 10)
        precondition(song.fitting(2) == 5 && song.fitting(99) == 30 && song.fitting(.nan) == 15)
        precondition(song.lines(from: 4.2, span: 10).map(\.text) == ["raz", "", "dwa"] && song.lines(from: 5, span: 7).map(\.text) == [""])
        precondition(song.matches("TYTUŁ") && song.matches("DWA") && song.matches(" ") && !song.matches("xyz"))
        // What Apple answers.
        let link = "https://audio-ssl.itunes.apple.com/itunes-assets/a.plus.aac.p.m4a"
        let item: [String: Any] = ["kind": "song", "trackId": 1499378607, "trackName": " Paper Planes ", "artistName": "Someone",
                                   "previewUrl": link, "trackTimeMillis": 200046,
                                   "artworkUrl100": "https://is1-ssl.mzstatic.com/image/thumb/a.jpg/100x100bb.jpg"]
        let found = Song(found: item)
        precondition(found?.title == "Paper Planes" && found?.id == "1499378607" && found?.preview == link && found?.online == true)
        precondition(found?.length == 30 && found?.clamped(99) == 15 && found?.whole == 200.046 && !song.online)
        precondition(found?.cover == "https://is1-ssl.mzstatic.com/image/thumb/a.jpg/200x200bb.jpg")
        precondition(Song.cover("https://example.com/a.jpg") == nil && Song.cover("https://is1-ssl.mzstatic.com.example.com/a.jpg") == nil)
        let refused: [[String: Any]] = [["kind": "music-video"], ["previewUrl": "https://example.com/a.m4a"], ["previewUrl": 1],
                                        ["trackName": " "], ["artistName": ""], ["trackId": "x"]]
        for change in refused {
            precondition(Song(found: item.merging(change) { _, new in new }) == nil, "\(change)")
        }
        let entry: [String: Any] = ["im:name": ["label": "Hit"], "im:artist": ["label": "Ktoś"], "id": ["attributes": ["im:id": "7"]],
                                    "link": [["attributes": ["href": "https://music.apple.com/us/album/x"]], ["attributes": ["href": link]]]]
        precondition(Song(charted: entry)?.preview == link && Song(charted: entry)?.id == "7" && Song(charted: [:]) == nil)
        precondition(Song.likelyShift(nil) == 45 && Song.likelyShift(200) == 45 && Song.likelyShift(70) == 40 && Song.likelyShift(20) == 0)
        // Words with times.
        let words = SongLine.read("[ar:Ktoś]\n[00:27.39]I been\n[01:00.96][02:00.5] I said\n[00:50.00]\nbez czasu")
        precondition(words.map(\.at) == [27.39, 50, 60.96, 120.5] && words.map(\.text) == ["I been", "", "I said", "I said"])
        let part = SongLine.fragment(words, shift: 45, start: 2)
        precondition(part.map(\.text) == ["", "I said"] && part[0].at == 5)
        precondition(SongLine.fragment(words, shift: 45, start: 8).map(\.text) == ["I said"])
        precondition(SongLine.fragment(words, shift: 45, start: 2, span: 30).count == 2 && SongLine.fragment(words, shift: 45, start: 2, span: 5).count == 1)
        let packed = SongLine.unpack(SongLine.pack(part))
        precondition(packed.map(\.text) == part.map(\.text) && abs(packed[1].at - 15.96) < 0.01)
        precondition(SongLine.pack((0..<200).map { SongLine(at: Double($0), text: "dwadzieścia znaków tu") }).count <= 1500)
        let line = SongLine(at: 10, text: "raz dwa")
        precondition(line.sung(at: 9, next: nil) == 0 && line.sung(at: 11, next: 11) == 1 && line.sung(at: 10.25, next: 10.5) == 0.5)
        // A few words at a time, in order, within their line; then a pause.
        let sung = SongLine.beats([SongLine(at: 2, text: "I gave chase but then I let you win"), SongLine(at: 6, text: "extraordinarily"), SongLine(at: 20, text: "")])
        precondition(sung.filter { $0.at < 6 }.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespaces) == "I gave chase but then I let you win")
        precondition(sung.allSatisfy { $0.text.split(separator: " ").count <= 3 } && zip(sung, sung.dropFirst()).allSatisfy { $0.at < $1.at })
        precondition(sung.first?.at == 2 && sung.contains { $0.text.isEmpty && $0.at > 6 && $0.at < 10 })
        precondition(sung[0].beat == ("I gave", "chase", "") && SongLine(at: 0, text: "").beat.key.isEmpty)
        // As many as fit together, all of them in order; a pause empties the frame.
        let pages = SongPage.pages([SongLine(at: 2, text: "I gave chase but then I let you win"), SongLine(at: 6, text: "extraordinarily"), SongLine(at: 20, text: ""),
                                    SongLine(at: 21, text: "a b c d e f g h i j k l m n")])
        precondition(pages.count == 4 && pages[0].words.count == 9 && pages[1].text == "extraordinarily" || pages.count == 3 && pages[0].words.count == 10)
        precondition(pages.allSatisfy { $0.words.count <= SongPage.full && $0.until > $0.at && $0.rows.flatMap { Array($0) } == Array($0.words.indices) })
        precondition(pages.map(\.text).joined(separator: " ") == "I gave chase but then I let you win extraordinarily a b c d e f g h i j k l m n")
        precondition(zip(pages, pages.dropFirst()).allSatisfy { $0.until <= $1.at } && pages[0].until < 20)
        precondition(pages[0].typed(by: 0) == 0 && pages[0].typed(by: 100) == pages[0].text.count)
        precondition(SongPage.pages([]).isEmpty)
        // The rows fill the frame, neither half of it nor twice as much.
        let filled = pages[0].rows.reduce(0.0) { $0 + SongPage.share / Double(pages[0].words[$1].map(\.text).joined(separator: " ").count) }
        precondition(filled > 0.75 && filled < 1.2)
        print("Song tests passed")
    }
}
