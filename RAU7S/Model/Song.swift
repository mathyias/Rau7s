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
    /// One of `kinds`, `audius` or `people`.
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

/// Songs of Audius, whose artists let apps play them, whole or in part, under the Open Music License.
extension Song {
    static let audius = "audius"
    var online: Bool { mood == Song.audius }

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

    /// Reads one song of an answer of Audius. Nil for what cannot be played here or should not be: songs for sale, sets
    /// that last for hours, songs marked explicit, those whose author forbids commercial use or changes, and versions of
    /// somebody else's song.
    init?(audius item: [String: Any]) {
        func yes(_ key: String) -> Bool { item[key] as? Bool == true }
        func text(_ key: String) -> String? { (item[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        guard let id = text("id"), id.count <= 40, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              let title = text("title")?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
              let user = item["user"] as? [String: Any], user["is_deactivated"] as? Bool != true,
              let artist = (user["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty,
              let link = text("permalink"), link.hasPrefix("/"), !link.hasPrefix("//"), link.count <= 300, !link.contains(where: \.isWhitespace),
              let length = (item["duration"] as? NSNumber)?.doubleValue, length >= Song.clip, length <= 900,
              yes("is_streamable"), !yes("is_stream_gated"), !yes("is_unlisted"), !yes("is_delete"),
              (item["access"] as? [String: Any])?["stream"] as? Bool != false,
              (item["allowed_api_keys"] as? [Any])?.isEmpty != false,
              text("parental_warning_type")?.localizedCaseInsensitiveContains("explicit") != true
                || text("parental_warning_type")?.localizedCaseInsensitiveContains("not") == true,
              text("license")?.contains("Non") != true, text("license")?.contains("NoDeriv") != true,
              text("cover_original_artist") == nil, text("cover_original_song_title") == nil,
              ((item["remix_of"] as? [String: Any])?["tracks"] as? [Any])?.isEmpty != false,
              title.range(of: Song.borrowed, options: [.regularExpression, .caseInsensitive]) == nil
        else { return nil }
        self.init(id: id, track: OnlineTrack(title: String(title.prefix(120)), artist: String(artist.prefix(120)),
                                                 link: link, length: length))
    }

    private static let borrowed =
        #"\b(remix(es)?|rmx|edit|bootleg|flip(ped)?|mash-?up|cover|rework|vip mix|sped up|slowed|nightcore|chopped|dj set|mixtape|unreleased|(wuki)?leak(ed)?|screwed|mix)\b"#
}
