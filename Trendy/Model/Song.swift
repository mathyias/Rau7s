import Foundation

struct SongLine: Codable, Equatable, Sendable {
    /// Seconds from the start of the song. An empty text is a pause.
    let at: Double
    let text: String
}

/// One song a post can carry. tools/songs.py writes them to Trendy/Music; those that are sung come with the words and
/// their times.
struct Song: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    /// One of `kinds`, `apple`, `audius` or `people`.
    let mood: String
    let link: String
    /// What its author lets others do with it, as a short name: CC BY 4.0, CC BY 3.0 or CC0.
    let license: String
    let length: Double
    /// Where the fragment offered first begins.
    let start: Double
    /// How loud each second is, 0...1.
    let levels: [Double]
    let lines: [SongLine]
    /// Who added it, when it is a sound of somebody's own.
    var owner: String?
    /// Where the open preview of a song of Apple's catalogue is.
    var preview: String?
    /// How long the whole song is, of which the preview is a part.
    var whole: Double?
    /// The picture of its album.
    var cover: String?

    /// A post carries this much of a song unless its author chooses otherwise, from the shortest to the longest.
    static let clip = 15.0
    static let shortest = 5.0
    static let longest = 30.0

    /// How the songs are grouped, in the order they are offered.
    static let kinds = ["funny", "hiphop", "dance", "groove", "happy", "strong", "calm", "sad", "holiday"]

    func clamped(_ start: Double, span: Double = Song.clip) -> Double {
        start.isFinite ? min(max(0, start), max(0, length - span)) : self.start
    }

    /// A length the fragment may have.
    func fitting(_ span: Double) -> Double {
        span.isFinite ? min(max(Song.shortest, span), min(Song.longest, max(Song.shortest, length))) : Song.clip
    }

    /// The line being sung at this moment, when there is one.
    func line(at time: Double) -> SongLine? {
        guard let line = lines.last(where: { $0.at <= time }), !line.text.isEmpty else { return nil }
        return line
    }

    /// The words of the fragment that begins here.
    func lines(from start: Double, span: Double = Song.clip) -> [SongLine] {
        SongLine.fragment(lines, shift: 0, start: start, span: span)
    }

    /// Finds a song by its title, its performer or a line of it.
    func matches(_ query: String) -> Bool {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return true }
        return ([title, artist] + lines.map(\.text)).contains { $0.localizedStandardContains(wanted) }
    }
}

/// Songs of Audius: no longer offered, but the posts that carry one still play it.
extension Song {
    static let audius = "audius"
    static let apple = "apple"
    var online: Bool { mood == Song.audius || preview != nil }

    static let people = "people"

    init(id: String, sound: PersonSound) {
        self.init(id: id, title: sound.title, artist: sound.artist, mood: Song.people, link: "", license: "",
                  length: sound.length, start: 0, levels: [], lines: [], owner: sound.owner)
    }

    init(id: String, track: OnlineTrack) {
        // Without the loudness of the song the fragment offered first lies past the beginning, where songs get going.
        self.init(id: id, title: track.title, artist: track.artist, mood: Song.audius, link: "https://audius.co" + track.link,
                  license: "Open Music License", length: track.length,
                  start: track.length > 60 ? (track.length * 0.3).rounded() : 0, levels: [], lines: [])
    }
}

// MARK: Apple's catalogue

extension Song {
    /// Every preview is this long.
    static let previewLength = 30.0

    init(id: String, apple track: AppleTrack) {
        self.init(id: id, title: track.title, artist: track.artist, mood: Song.apple,
                  link: "https://music.apple.com/us/song/\(id)", license: "", length: Song.previewLength, start: 0,
                  levels: [], lines: SongLine.unpack(track.lyrics), preview: track.preview, whole: track.whole, cover: track.cover.flatMap(Song.cover))
    }

    private init?(number: String, title: String?, artist: String?, preview: String?, whole: Double?, cover: String?) {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
              let artist = artist?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty,
              !number.isEmpty, number.count <= 20, number.allSatisfy({ $0.isASCII && $0.isNumber }),
              let preview, Song.isPreview(preview) else { return nil }
        self.init(id: number, apple: AppleTrack(title: String(title.prefix(120)), artist: String(artist.prefix(120)),
                                                preview: preview, cover: cover.flatMap(Song.cover), whole: whole))
    }

    /// One result of a search.
    init?(found item: [String: Any]) {
        guard item["kind"] as? String == "song", let number = (item["trackId"] as? NSNumber)?.stringValue else { return nil }
        self.init(number: number, title: item["trackName"] as? String, artist: item["artistName"] as? String,
                  preview: item["previewUrl"] as? String,
                  whole: (item["trackTimeMillis"] as? NSNumber).map { $0.doubleValue / 1000 },
                  cover: item["artworkUrl100"] as? String)
    }

    /// One place of a chart.
    init?(charted entry: [String: Any]) {
        func label(_ key: String) -> String? { (entry[key] as? [String: Any])?["label"] as? String }
        let number = ((entry["id"] as? [String: Any])?["attributes"] as? [String: Any])?["im:id"] as? String
        let links = (entry["link"] as? [[String: Any]] ?? []).compactMap { ($0["attributes"] as? [String: Any])?["href"] as? String }
        self.init(number: number ?? "", title: label("im:name"), artist: label("im:artist"),
                  preview: links.first(where: Song.isPreview), whole: nil,
                  cover: (entry["im:image"] as? [[String: Any]])?.last?["label"] as? String)
    }

    /// Only Apple's own files are ever played.
    static func isPreview(_ link: String) -> Bool {
        link.count <= 400 && link.hasPrefix("https://audio-ssl.itunes.apple.com/") && link.hasSuffix(".m4a")
            && !link.contains(where: \.isWhitespace)
    }

    /// The same picture in one size, sharp enough for every place it has. Only from Apple's own server.
    static func cover(_ link: String) -> String? {
        guard link.count <= 390, link.range(of: #"^https://is[0-9]-ssl\.mzstatic\.com/[^\s]+$"#, options: .regularExpression) != nil,
              let end = link.lastIndex(of: "/") else { return nil }
        return String(link[..<end]) + "/200x200bb.jpg"
    }

    /// The second of the whole song at which its preview most often begins; put right by ear when it is another one.
    static func likelyShift(_ whole: Double?) -> Double {
        guard let whole else { return 45 }
        return max(0, min(45, whole - previewLength))
    }
}

extension SongLine {
    /// Reads words with times: "[01:02.50]text", also with several times before one line.
    static func read(_ text: String) -> [SongLine] {
        var lines: [SongLine] = []
        for row in text.split(whereSeparator: \.isNewline) {
            var rest = row[...], times: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<end].split(separator: ":")
                if parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) { times.append(minutes * 60 + seconds) }
                rest = rest[rest.index(after: end)...]
            }
            let words = String(rest.trimmingCharacters(in: .whitespaces).prefix(120))
            lines += times.map { SongLine(at: $0, text: words) }
        }
        return lines.sorted { $0.at < $1.at }
    }

    /// Exactly the words heard in a fragment: not a line that is already over when it begins, nor one of which only the first
    /// sound would be heard at its end. The preview begins at `shift` of the whole song; the times are those in the preview.
    static func fragment(_ lines: [SongLine], shift: Double, start: Double, span: Double = Song.clip) -> [SongLine] {
        let moved = lines.map { SongLine(at: $0.at - shift, text: $0.text) }
        let first = moved.lastIndex { $0.at <= start }.flatMap { index in
            moved[index].sung(at: start, next: moved.indices.contains(index + 1) ? moved[index + 1].at : nil) < 0.8 ? index : nil
        }
        let inside = moved.indices.filter { ($0 == first || moved[$0].at > start) && moved[$0].at < start + span - 0.4 }
        // The one that is already being sung begins with the fragment.
        return inside.prefix(30).map { SongLine(at: max(start, moved[$0].at), text: moved[$0].text) }
    }

    static func pack(_ lines: [SongLine]) -> String {
        var text = ""
        for line in lines {
            let row = String(format: "%.2f ", locale: Locale(identifier: "en_US_POSIX"), line.at)
                + line.text.replacingOccurrences(of: "\n", with: " ") + "\n"
            guard text.count + row.count <= 1500 else { break }
            text += row
        }
        return text
    }

    static func unpack(_ text: String) -> [SongLine] {
        text.split(separator: "\n").compactMap { row in
            let parts = row.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
            guard let at = Double(parts[0]), at.isFinite else { return nil }
            return SongLine(at: at, text: parts.count > 1 ? String(parts[1]) : "")
        }
    }

    /// The lines cut into a few words each. An empty one follows where nobody sings for a while. When each word is sung is
    /// written nowhere, so it goes by the length of the words within their line.
    static func beats(_ lines: [SongLine]) -> [SongLine] {
        var result: [SongLine] = []
        for (index, line) in lines.enumerated() {
            guard !line.text.isEmpty else { result.append(line); continue }
            var parts: [[Substring]] = []
            for word in line.text.split(separator: " ") {
                if let last = parts.last, last.count < 3, last.reduce(0, { $0 + $1.count }) + word.count <= 13 { parts[parts.count - 1].append(word) }
                else { parts.append([word]) }
            }
            let usual = 0.5 + Double(line.text.count) * 0.075
            let gap = lines.indices.contains(index + 1) ? max(0.4, lines[index + 1].at - line.at) : usual * 1.3
            // Most of the time to the next line is sung, unless that is a long way off.
            let length = gap > usual * 2 ? usual * 1.3 : gap * 0.92
            let letters = Double(max(1, parts.joined().reduce(0) { $0 + $1.count }))
            var before = 0
            for part in parts {
                result.append(SongLine(at: line.at + length * Double(before) / letters, text: part.joined(separator: " ")))
                before += part.reduce(0) { $0 + $1.count }
            }
            if gap - length > 0.8 { result.append(SongLine(at: line.at + length + 0.4, text: "")) }
        }
        return result
    }

    /// The word of a few that is written large, with those before and after it.
    var beat: (before: String, key: String, after: String) {
        let words = text.split(separator: " ").map(String.init)
        guard let longest = words.map(\.count).max(), let index = words.lastIndex(where: { $0.count == longest }) else { return ("", text, "") }
        return (words[..<index].joined(separator: " "), words[index], words[(index + 1)...].joined(separator: " "))
    }

    /// How much of the line has been sung, 0...1. Only the beginning of a line is known: the rest goes by its length.
    func sung(at time: Double, next: Double?) -> Double {
        let long = 0.5 + Double(text.count) * 0.075
        let length = max(0.4, min(long, (next ?? .infinity) - at))
        return min(1, max(0, (time - at) / length))
    }
}

/// What stands in the frame at one time: as many words as fit, coming one after another, until the frame is full and a
/// new page begins.
struct SongPage: Equatable, Sendable {
    struct Word: Equatable, Sendable {
        let at: Double
        let text: String
    }

    let words: [Word]
    /// Until when it stays: the beginning of the next one, or of a pause.
    let until: Double
    let rows: [Range<Int>]

    init(words: [Word], until: Double) {
        self.words = words
        self.until = until
        rows = Self.cut(words)
    }

    var at: Double { words.first?.at ?? 0 }
    var text: String { words.map(\.text).joined(separator: " ") }
    static let full = 11

    static func pages(_ lines: [SongLine]) -> [SongPage] {
        var pages: [SongPage] = [], open: [Word] = []
        func close(_ until: Double) {
            if !open.isEmpty { pages.append(SongPage(words: open, until: until)) }
            open = []
        }
        for (index, line) in lines.enumerated() {
            let texts = line.text.split(separator: " ").map(String.init)
            guard !texts.isEmpty else { close(line.at); continue }
            let next = lines.indices.contains(index + 1) ? lines[index + 1] : nil
            let usual = 0.5 + Double(line.text.count) * 0.075
            let gap = next.map { max(0.4, $0.at - line.at) } ?? usual * 1.3
            // Most of the time to the next line is sung, unless that is a long way off.
            let length = gap > usual * 2 ? usual * 1.3 : gap * 0.92
            let letters = Double(max(1, texts.reduce(0) { $0 + $1.count }))
            var before = 0
            var words: [Word] = []
            for text in texts {
                words.append(Word(at: line.at + length * Double(before) / letters, text: text))
                before += text.count
            }
            if open.count + words.count > full { close(line.at) }
            // A line too long for one page is cut in equal parts.
            let parts = (words.count + full - 1) / full, size = (words.count + parts - 1) / parts
            for part in 0..<parts {
                if part > 0 { close(words[part * size].at) }
                open += words[(part * size)..<min(words.count, (part + 1) * size)]
            }
            let end = line.at + length
            if next == nil { close(end + 3) } else if gap - length > 2 { close(end + 1.6) }
        }
        close(.infinity)
        return pages
    }

    /// Every row is written as wide as the frame, so a short one is large and a long one small. Of all the ways to cut the
    /// page the one is taken that fills the height of the frame best and has the most different rows.
    private static func cut(_ words: [Word]) -> [Range<Int>] {
        guard words.count > 1 else { return words.isEmpty ? [] : [0..<1] }
        let letters = words.map(\.text.count)
        var best: [Range<Int>] = [], least = Double.infinity
        for mask in 0..<(1 << (words.count - 1)) {
            var rows: [Range<Int>] = [], from = 0
            for index in 1...words.count where index == words.count || mask & (1 << (index - 1)) != 0 {
                rows.append(from..<index)
                from = index
            }
            guard rows.allSatisfy({ $0.count <= 4 }) else { continue }
            let widths = rows.map { row in Double(max(3, letters[row].reduce(row.count - 1, +))) }
            let high = widths.reduce(0) { $0 + min(0.6, 1 / $1) * Self.share }
            let spread = 1 - (widths.min() ?? 1) / (widths.max() ?? 1)
            let price = (high > 1 ? (high - 1) * 2.5 : 1 - high) - spread * 0.12
            if price < least { least = price; best = rows }
        }
        return best
    }

    /// The height of a row of one letter, as a part of the height of the frame.
    static let letter = 0.78, line = 1.06, share = line / letter / 0.7

    /// How many letters are there by then, the spaces between the words counted, when it is written as on a keyboard.
    func typed(by time: Double) -> Int {
        var count = 0
        for (index, word) in words.enumerated() {
            guard word.at <= time else { break }
            let long = max(0.08, min(Double(word.text.count) * 0.09, (words.indices.contains(index + 1) ? words[index + 1].at : until) - word.at))
            count += Int((min(1, (time - word.at) / long) * Double(word.text.count)).rounded(.up)) + (index == 0 ? 0 : 1)
        }
        return count
    }
}
