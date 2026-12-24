import Foundation

struct SongLine: Codable, Equatable, Sendable {
    /// Seconds from the start of the song. An empty text is a pause.
    let at: Double
    let text: String
}

/// One song a post can carry. tools/songs.py writes them to RAU7S/Music; those that are sung come with the words and
/// their times.
struct Song: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    /// One of `kinds`.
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

    /// A post carries fifteen seconds of a song.
    static let clip = 15.0

    /// How the songs are grouped, in the order they are offered.
    static let kinds = ["funny", "hiphop", "dance", "groove", "happy", "strong", "calm", "sad", "holiday"]

    var lastStart: Double { max(0, length - Song.clip) }

    func clamped(_ start: Double) -> Double {
        start.isFinite ? min(max(0, start), lastStart) : self.start
    }

    /// The line being sung at this moment, when there is one.
    func line(at time: Double) -> SongLine? {
        guard let line = lines.last(where: { $0.at <= time }), !line.text.isEmpty else { return nil }
        return line
    }

    /// The words of the fragment that begins here.
    func lines(from start: Double) -> [SongLine] {
        var found = lines.filter { $0.at > start && $0.at < start + Song.clip && !$0.text.isEmpty }
        if let first = line(at: start) { found.insert(first, at: 0) }
        return found
    }

    /// Finds a song by its title, its performer or a line of it.
    func matches(_ query: String) -> Bool {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return true }
        return ([title, artist] + lines.map(\.text)).contains { $0.localizedStandardContains(wanted) }
    }
}
