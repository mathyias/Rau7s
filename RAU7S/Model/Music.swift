import AVFoundation
import SwiftUI

/// The songs that come with the app.
enum SongBook {
    static let all: [Song] = {
        guard let url = Bundle.main.url(forResource: "songs", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Song].self, from: data)) ?? []
    }()

    static func song(_ id: String) -> Song? { all.first { $0.id == id } }
}

extension SongBook {
    static func song(_ music: PostMusic) -> Song? {
        if let sound = music.sound { return Song(id: music.song, sound: sound) }
        if let track = music.apple { return !AppleMusic.allowed ? nil : Song(id: music.song, apple: track) }
        guard let track = music.track else { return song(music.song) }
        return Song(id: music.song, track: track)
    }
}

extension PostMusic {
    init(_ song: Song) {
        self.init(song: song.id, start: song.start, words: !song.lines.isEmpty,
                  track: song.mood == Song.audius ? OnlineTrack(title: song.title, artist: song.artist,
                                                   link: String(song.link.dropFirst("https://audius.co".count)),
                                                   length: song.length) : nil,
                  sound: song.owner.map { PersonSound(title: song.title, artist: song.artist, owner: $0, length: song.length) },
                  apple: song.preview.map { AppleTrack(title: song.title, artist: song.artist, preview: $0, cover: song.cover,
                                                       lyrics: SongLine.pack(song.lines), whole: song.whole) })
    }
}

/// Apple's catalogue: its search and its charts, and the half a minute of each song that it lets anybody hear.
enum AppleMusic {
    /// Turned off for everybody from the admin page of the website; posts then stay without their song.
    static var allowed = true

    /// The kinds of the charts, by Apple's numbers.
    static let genres: [(name: String, number: Int)] = [("Pop", 14), ("Hip-hop", 18), ("R&B", 15), ("Dance", 17),
                                                        ("Elektronika", 7), ("Rock", 21), ("Alternatywa", 20), ("Latin", 12)]

    /// The songs of the country of the phone.
    private static var country: String {
        let code = Locale.current.region?.identifier ?? ""
        return code.count == 2 && code.allSatisfy { $0.isASCII && $0.isLetter } ? code : "US"
    }

    private static func ask(_ url: URL) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let answer = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw URLError(.badServerResponse) }
        return answer
    }

    private static func ask(_ path: String, _ query: [String: String]) async throws -> [Song] {
        var parts = URLComponents(string: "https://itunes.apple.com/" + path)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return (try await ask(parts.url!)["results"] as? [[String: Any]] ?? []).compactMap { Song(found: $0) }
    }

    /// What people buy now, or what answers the words.
    static func songs(_ words: String, genre: Int?) async throws -> [Song] {
        func look(_ country: String) async throws -> [Song] {
            if words.isEmpty {
                let kind = genre.map { "/genre=\($0)" } ?? ""
                let url = URL(string: "https://itunes.apple.com/\(country.lowercased())/rss/topsongs/limit=100\(kind)/json")!
                let feed = try await ask(url)["feed"] as? [String: Any]
                return (feed?["entry"] as? [[String: Any]] ?? []).compactMap { Song(charted: $0) }
            }
            return try await ask("search", ["term": words, "media": "music", "entity": "song", "limit": "100", "country": country])
        }
        var songs = (try? await look(country)) ?? []
        // A country without a shop of its own.
        if songs.isEmpty { songs = try await look("US") }
        var seen = Set<String>()
        // The same recording stands on several albums.
        return songs.filter { seen.insert(($0.title + "\n" + $0.artist).lowercased()).inserted }
    }

    /// How long the whole song is, for one that came with a post.
    static func whole(_ id: String) async -> Double? {
        for shop in [country, "US"] {
            if let song = try? await ask("lookup", ["id": id, "country": shop]).first { return song.whole }
        }
        return nil
    }

    static func load(_ song: Song) async throws -> Data {
        if let data = SoundFiles.ready(song.id) { return data }
        guard let link = song.preview, Song.isPreview(link), let url = URL(string: link) else { throw LibraryError.incomplete }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        SoundFiles.keep(data, song.id)
        return data
    }
}

/// The words of songs with their times, from the open library LRCLIB.
@MainActor
enum Lyrics {
    private static var known: [String: [SongLine]] = [:]

    /// Empty when nobody has written them down.
    static func load(_ id: String, title: String, artist: String, whole: Double?) async throws -> [SongLine] {
        if let lines = known[id] { return lines }
        // "Song (feat. Somebody)" and "One & Two" are kept there under the plain names.
        let plain = title.replacingOccurrences(of: #"\s*[\(\[].*$| - .*$"#, with: "", options: .regularExpression)
        let first = artist.replacingOccurrences(of: #"\s*(,|&| feat\.| x ).*$"#, with: "", options: .regularExpression)
        var found: [[String: Any]] = []
        for (name, who) in [(title, artist), (plain.isEmpty ? title : plain, first.isEmpty ? artist : first)] {
            var parts = URLComponents(string: "https://lrclib.net/api/search")!
            parts.queryItems = [URLQueryItem(name: "track_name", value: name), URLQueryItem(name: "artist_name", value: who)]
            // A plus stands for a space there.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            var request = URLRequest(url: parts.url!)
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            found = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? [])
                .filter { ($0["syncedLyrics"] as? String)?.isEmpty == false }
            if let whole {
                // Another version of the song has its words at other times.
                func off(_ item: [String: Any]) -> Double { abs(((item["duration"] as? NSNumber)?.doubleValue ?? 0) - whole) }
                found = found.filter { off($0) <= 3 }.sorted { off($0) < off($1) }
            }
            if !found.isEmpty { break }
        }
        let lines = (found.first?["syncedLyrics"] as? String).map(SongLine.read) ?? []
        known[id] = lines
        return lines
    }
}

extension Song {
    /// Its sound has to be fetched whole before it can be heard.
    var fetched: Bool { owner != nil || preview != nil }
    var url: URL? {
        mood == Song.audius ? URL(string: "https://api.audius.co/v1/tracks/\(id)/stream?app_name=Trendy")
            : Bundle.main.url(forResource: id, withExtension: "m4a")
    }
}

/// The sound of a song, from the app or from the net.
@MainActor
private enum Voice {
    case file(AVAudioPlayer)
    case stream(AVPlayer)

    init?(_ song: Song) {
        if song.fetched {
            // Loaded beforehand (see MusicPlayer.play). A short sound goes round by itself, without a gap.
            guard let data = SoundFiles.ready(song.id), let player = try? AVAudioPlayer(data: data) else { return nil }
            if song.owner != nil { player.numberOfLoops = -1 }
            self = .file(player)
            return
        }
        guard let url = song.url else { return nil }
        if song.online {
            let item = AVPlayerItem(url: url)
            item.preferredForwardBufferDuration = Song.clip
            self = .stream(AVPlayer(playerItem: item))
        } else {
            guard let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
            self = .file(player)
        }
    }

    var time: Double {
        switch self {
        case .file(let player): return player.currentTime
        case .stream(let player):
            let time = player.currentTime().seconds
            return time.isFinite ? time : 0
        }
    }

    /// Playing, or about to once enough of it has come.
    var isPlaying: Bool {
        switch self {
        case .file(let player): return player.isPlaying
        case .stream(let player): return player.timeControlStatus != .paused && player.currentItem?.status != .failed
        }
    }

    var isWaiting: Bool {
        if case .stream(let player) = self { return player.timeControlStatus == .waitingToPlayAtSpecifiedRate }
        return false
    }

    func play() -> Bool {
        switch self {
        case .file(let player): return player.play()
        case .stream(let player): player.play(); return true
        }
    }

    func pause() {
        switch self {
        case .file(let player): player.pause()
        case .stream(let player): player.pause()
        }
    }

    func stop() {
        switch self {
        case .file(let player): player.stop()
        case .stream(let player): player.pause(); player.replaceCurrentItem(with: nil)
        }
    }

    func seek(_ time: Double) {
        switch self {
        case .file(let player): player.currentTime = time
        case .stream(let player): player.seek(to: CMTime(seconds: time, preferredTimescale: 600))
        }
    }

    func volume(_ volume: Float, over seconds: Double) {
        switch self {
        case .file(let player): player.setVolume(volume, fadeDuration: seconds)
        case .stream(let player):
            guard seconds > 0 else { player.volume = volume; return }
            let from = player.volume
            Task {
                for step in 1...5 {
                    player.volume = from + (volume - from) * Float(step) / 5
                    try? await Task.sleep(for: .seconds(seconds / 5))
                }
            }
        }
    }
}

/// Plays the fragment of one song at a time, round and round, and knows for whom (a post, the editor). Nothing starts
/// by itself: it takes a tap on the song, a held photo, or a film once the sound of films has been turned on.
@MainActor
final class MusicPlayer: ObservableObject {
    static let shared = MusicPlayer()

    @Published private(set) var owner: String?
    private(set) var song: Song?
    private var start = 0.0
    private var span = Song.clip
    private var player: Voice?
    private var loop: Task<Void, Never>?
    /// Round and round; false while a film is being taken to the song.
    private var turns = true
    /// The film on which the song lies: the song goes with it, or lips would miss the words.
    private var film: (owner: String, player: () -> AVPlayer?)?

    /// Somebody has stopped it by hand: nothing may start it again but a hand.
    var rested = false

    /// It waits where it is, for as long as a finger holds the picture.
    private var held = false

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil,
                                               queue: .main) { _ in
            Task { @MainActor in MusicPlayer.shared.stop() }
        }
    }

    /// Where in the song it is right now.
    var time: Double { player?.time ?? start }

    /// It is heard already, not only on its way.
    var sounds: Bool { player?.isPlaying == true && player?.isWaiting == false }

    func hold(_ on: Bool) {
        guard held != on else { return }
        held = on
        if on { player?.pause() } else { _ = player?.play() }
    }

    func lie(on player: AVPlayer, for owner: String) { film = (owner, { [weak player] in player }) }

    static func fetch(_ song: Song) async throws {
        guard song.fetched, SoundFiles.ready(song.id) == nil else { return }
        if let maker = song.owner { _ = try await SoundFiles.load(song.id, owner: maker) }
        else { _ = try await AppleMusic.load(song) }
    }

    func play(_ song: Song, from start: Double, for owner: String, span: Double = Song.clip, turns: Bool = true, at: Double? = nil) {
        rested = false
        let span = song.fitting(span), start = song.clamped(start, span: span)
        if self.owner == owner, self.song?.id == song.id, self.start == start, self.span == span, self.turns == turns, player?.isPlaying == true { return }
        self.turns = turns
        if song.fetched, SoundFiles.ready(song.id) == nil {
            // Already on its way for the same listener.
            if self.owner == owner, self.song?.id == song.id, self.start == start, self.span == span, player == nil { return }
            loop?.cancel()
            player?.stop()
            player = nil
            self.song = song
            self.start = start
            self.span = span
            self.owner = owner
            loop = Task {
                try? await Self.fetch(song)
                guard !Task.isCancelled else { return }
                if SoundFiles.ready(song.id) == nil { stop(for: owner) } else { play(song, from: start, for: owner, span: span, turns: turns, at: at) }
            }
            return
        }
        guard let next = Voice(song) else { return }
        loop?.cancel()
        player?.stop()
        // Somebody asked to hear it, so the silent switch does not hush it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        // It can go on from the middle of the fragment.
        next.seek(at.map { min(max(start, $0), start + span) } ?? start)
        next.volume(0, over: 0)
        guard next.play() else { return }
        next.volume(0.9, over: 0.25)
        if held { next.pause() }
        player = next
        self.song = song
        self.start = start
        self.span = span
        self.owner = owner
        loop = Task {
            var waited = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                if held { continue }
                let place = next.time
                // A call or another app can stop the sound; the sign on the card then has to say so.
                guard next.isPlaying else { stop(for: owner); return }
                // A song that does not come, for want of the net or because its author took it away.
                waited = next.isWaiting ? waited + 1 : 0
                guard waited < 150 else { stop(for: owner); return }
                if song.owner == nil, let film, film.owner == owner, let player = film.player(), player.rate > 0 {
                    // A film longer than the fragment hears it again from its beginning.
                    let wanted = start + max(0, player.currentTime().seconds).truncatingRemainder(dividingBy: span)
                    // A streamed song needs a moment after every jump, so it is left alone longer.
                    if wanted.isFinite, abs(place - wanted) > (song.fetched ? 0.12 : 0.6), wanted < song.length { next.seek(wanted) }
                    continue
                }
                if song.owner == nil, turns, place >= start + span - 0.3 {
                    next.volume(0, over: 0.25)
                    try? await Task.sleep(for: .milliseconds(260))
                    guard !Task.isCancelled else { return }
                    next.seek(start)
                    next.volume(0.9, over: 0.25)
                }
            }
        }
    }

    /// Without an owner it stops whatever plays; with one, only what plays for that owner.
    func stop(for owner: String? = nil) {
        guard let playing = self.owner, owner == nil || owner == playing else { return }
        loop?.cancel()
        loop = nil
        self.owner = nil
        song = nil
        let ending = player
        player = nil
        ending?.volume(0, over: 0.2)
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            ending?.stop()
            // Whoever was playing music before gets the speaker back, unless another song has begun meanwhile.
            // A film on the screen keeps it: taken away, the film would stop as well.
            if self.owner == nil, FilmStage.shared.current == nil, !FilmStage.shared.covered {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }
}

/// The picture of the album, or a note where there is none.
struct SongCover: View {
    let song: Song
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
        AsyncImage(url: song.cover.flatMap(URL.init(string:))) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Color.white.opacity(0.12)
                Image(systemName: "music.note").font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.8) }
        .accessibilityHidden(true)
    }
}

/// The song of a post on its card: title and performer, and a tap to hear it or to stop it.
struct MusicChip: View {
    let song: Song
    let music: PostMusic
    let owner: String
    @ObservedObject private var player = MusicPlayer.shared

    var body: some View {
        let playing = player.owner == owner
        Button {
            // The song is the sound of the post: turned on here, the next posts are heard as well.
            FilmStage.shared.loud = !playing
            if playing { player.stop(for: owner) } else { player.play(song, from: music.start, for: owner, span: music.span) }
        } label: {
            HStack(spacing: 7) {
                if song.cover != nil { SongCover(song: song, size: 20) }
                if song.cover == nil || playing {
                    Image(systemName: playing ? "waveform" : "music.note")
                        .symbolEffect(.variableColor.iterative, isActive: playing)
                        .frame(width: 16)
                }
                Text(verbatim: "\(song.title) · \(song.artist)").lineLimit(1)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 11).frame(height: 28)
            .background(.black.opacity(0.42), in: Tile())
            .overlay { Tile().strokeBorder(.white.opacity(0.22), lineWidth: 0.8) }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(playing ? LocalizedStringKey("Zatrzymaj muzykę") : LocalizedStringKey("Odtwórz muzykę"))
        .accessibilityValue("\(song.title), \(song.artist)")
    }
}

/// The song of a photo, played as the sound of a film is: once the sound is on, by itself when the feed rests on the post.
struct PhotoSong: View {
    let post: Post
    let music: PostMusic
    /// The post on the page it is on, as FilmStage calls it.
    let key: String
    @ObservedObject private var stage = FilmStage.shared
    @Environment(\.scenePhase) private var scene
    @State private var visible = false

    private var heard: Bool { stage.loud && visible && !stage.covered && scene == .active && stage.current == key }

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { visible = true }
            .onDisappear { visible = false; MusicPlayer.shared.stop(for: post.id) }
            .onChange(of: heard, initial: true) { _, on in
                if !on { MusicPlayer.shared.stop(for: post.id) }
                else if let song = SongBook.song(music) { MusicPlayer.shared.play(song, from: music.start, for: post.id, span: music.span) }
            }
    }
}

/// The words of the song over the picture as they are sung, where the author put them.
struct SongWords: View {
    let music: PostMusic
    let owner: String
    /// Given where the words can still be moved. Their first line then stands there also while nothing plays.
    var place: Binding<PostMusic?>?
    /// The person before the camera, while it runs.
    var room: WordRoom?
    /// The film itself shows them already. Here they are only taken hold of, and seen while they are moved.
    var inFilm = false
    @ObservedObject private var player = MusicPlayer.shared
    @State private var origin: CGPoint?

    var body: some View {
        GeometryReader { proxy in
            let lines = music.lines
            let size = 25 * min(1.5, proxy.size.width / 340)
            let playing = player.owner == owner
            if playing || place != nil, !lines.isEmpty {
                TimelineView(.periodic(from: .now, by: playing ? 0.1 : room == nil ? 60 : 0.8)) { _ in
                    let time = playing ? player.time : nil
                    let index = time.map { now in lines.lastIndex { $0.at <= now + 0.05 } } ?? lines.firstIndex { $0.at >= music.start && !$0.text.isEmpty }
                    let line = index.flatMap { lines[$0].text.isEmpty ? nil : lines[$0] }
                    let spot = line.map { self.spot($0, sung: playing) }
                    ZStack {
                        ZStack {
                            if let index, let line, let spot {
                                WordLook(line: line, next: lines.indices.contains(index + 1) ? lines[index + 1].at : nil, time: time,
                                         style: music.place == .behind ? music.style.behind : music.style, font: music.font,
                                         size: size * spot.scale, width: proxy.size.width * spot.width)
                                    .frame(width: proxy.size.width * spot.width)
                                    .position(x: proxy.size.width * spot.x, y: proxy.size.height * spot.y)
                                    .id(index)
                                    .transition(.asymmetric(insertion: .scale(scale: 0.88, anchor: UnitPoint(x: spot.x, y: spot.y)).combined(with: .opacity),
                                                            removal: .opacity))
                            }
                        }
                        .animation(.snappy(duration: 0.22), value: index)
                        .animation(.snappy(duration: 0.35), value: playing || origin != nil ? nil : spot)
                        .opacity(inFilm && origin == nil ? 0 : 1)
                        .allowsHitTesting(false)
                        .behind(music.place == .behind ? room : nil)
                        if place != nil, let spot { handle(spot, proxy.size, size) }
                    }
                }
                // Another pace is another clock: the old one would go on waiting for its next minute.
                .id(playing)
            }
        }
        .coordinateSpace(name: "words")
        .dynamicTypeSize(.large)
        .accessibilityHidden(true)
        .allowsHitTesting(place != nil)
    }

    private func spot(_ line: SongLine, sung: Bool) -> WordSpot {
        switch music.place {
        case .behind: return music.behind(line)
        case .avoid:
            if let room { return room.spot(line, music, sung: sung) }
            if let spot = music.spot(at: line.at - music.start) { return spot }
        case .free: break
        }
        return WordSpot(at: 0, x: music.x, y: music.y, scale: music.grown, width: min(0.98, WordPlacer.wide * max(1, music.grown)))
    }

    /// What the finger takes hold of. Words that are moved by hand stay where they are put.
    private func handle(_ spot: WordSpot, _ frame: CGSize, _ size: CGFloat) -> some View {
        Color.clear
            .frame(width: frame.width * spot.width, height: size * 3 * spot.scale)
            .contentShape(Rectangle())
            .position(x: frame.width * spot.x, y: frame.height * spot.y)
            // Other letters, as with a clock or a date.
            .onTapGesture { place?.wrappedValue?.changeLetters() }
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("words"))
                .onChanged { value in
                    let from = origin ?? CGPoint(x: spot.x, y: spot.y)
                    origin = from
                    var x = min(0.75, max(0.25, from.x + value.translation.width / frame.width))
                    // It rests in the middle.
                    if abs(x - 0.5) < 0.03 { x = 0.5 }
                    guard let place, var moved = place.wrappedValue else { return }
                    if moved.place == .avoid { moved.place = .free }
                    moved.x = x
                    moved.y = min(0.92, max(0.08, from.y + value.translation.height / frame.height))
                    place.wrappedValue = moved
                }
                .onEnded { _ in origin = nil })
    }
}

extension PostMusic {
    /// The words of the fragment as they are shown one after another.
    @MainActor var lines: [SongLine] {
        let lines = SongBook.song(self)?.lines(from: start, span: span) ?? []
        return style == .beat ? SongLine.beats(lines) : lines
    }

    /// Behind somebody the words are large already; what two fingers made of them counts on top of that.
    func behind(_ line: SongLine) -> WordSpot {
        var spot = WordPlacer.behind(line.text, style, x: x, y: y)
        spot.scale *= grown
        return spot
    }

    var lettering: Lettering {
        let all = Lettering.allCases
        return font.flatMap { all.indices.contains($0) ? all[$0] : nil } ?? .bold
    }

    mutating func changeLetters() { font = ((Lettering.allCases.firstIndex(of: lettering) ?? 0) + 1) % Lettering.allCases.count }
}

/// Everything but the person before the camera.
private struct Cutout: View {
    @ObservedObject var room: WordRoom

    var body: some View {
        if let cut = room.cut { Image(decorative: cut, scale: 1).resizable().interpolation(.high) } else { Rectangle() }
    }
}

private extension View {
    /// Only what the person does not stand before is seen. In the feed nothing is masked, and that costs nothing.
    @ViewBuilder func behind(_ room: WordRoom?) -> some View {
        if let room { mask { Cutout(room: room) } } else { self }
    }
}

extension WordStyle {
    /// Behind somebody the words do not light up one after another.
    var behind: WordStyle { self == .karaoke ? .line : self }
}

/// One line of a song in the chosen style.
struct WordLook: View {
    let line: SongLine
    var next: Double?
    var time: Double?
    let style: WordStyle
    var font: Int?
    let size: CGFloat
    /// How wide it may be.
    let width: CGFloat

    /// One kind of letters for all the words of a song: only their size changes.
    private func letters(_ size: CGFloat) -> Font {
        let all = Lettering.allCases
        guard let font, all.indices.contains(font), all[font] != .bold else { return .display(size) }
        return all[font].font(size)
    }

    /// The main word as large as it fits, the others small over and under it. The large one always stands in the same
    /// place, so the eye rests while the words change.
    private var beat: some View {
        let part = line.beat
        let letters = Double(max(1, line.text.count))
        let sung = time.map { line.sung(at: $0, next: next) * letters } ?? letters
        let main = sung >= Double(part.before.count) * 0.7, last = sung >= Double(part.before.count + part.key.count) * 0.8
        // The size of the letters is a part of the width of the picture; `size` is that of an ordinary line.
        let large = min(size * 2.58, width * 0.98 / (CGFloat(max(1, part.key.count)) * 0.86))
        let row = size * 1.05
        func small(_ text: String, shown: Bool) -> some View {
            Text(verbatim: text).font(letters(size * 0.86))
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(height: row)
                .opacity(shown ? 1 : 0)
        }
        return Text(verbatim: part.key).font(letters(large))
            .lineLimit(1).minimumScaleFactor(0.3)
            .opacity(main ? 1 : 0)
            .scaleEffect(main ? 1 : 0.85, anchor: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) { small(part.before, shown: true).offset(y: -row * 0.86) }
            .overlay(alignment: .bottomLeading) { small(part.after, shown: last).offset(y: row * 0.86) }
            .padding(.vertical, row)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.7), radius: size / 5, y: 1)
            .animation(.snappy(duration: 0.14), value: [main, last])
    }

    var body: some View {
        switch style {
        case .beat: beat
        case .line:
            Text(verbatim: line.text).font(letters(size)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.7), radius: size / 5, y: 1).multilineTextAlignment(.center)
        case .karaoke:
            Text(Self.sung(line.text, time.map { line.sung(at: $0, next: next) } ?? 1)).font(letters(size))
                .shadow(color: .black.opacity(0.7), radius: size / 5, y: 1).multilineTextAlignment(.center)
        case .plate:
            Text(verbatim: line.text).font(letters(size * 0.82)).foregroundStyle(.white).multilineTextAlignment(.center)
                .padding(.horizontal, size * 0.56).padding(.vertical, size * 0.32)
                .background(Color.brand, in: RoundedRectangle(cornerRadius: size * 0.48, style: .continuous))
        }
    }

    /// Word after word lights up.
    private static func sung(_ text: String, _ part: Double) -> AttributedString {
        var result = AttributedString()
        var before = 0
        for (index, word) in text.split(separator: " ").enumerated() {
            var piece = AttributedString((index == 0 ? "" : " ") + word)
            piece.foregroundColor = .white.opacity(Double(before) < part * Double(max(1, text.count)) ? 1 : 0.4)
            before += word.count + 1
            result += piece
        }
        return result
    }
}
