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
        guard let track = music.track else { return song(music.song) }
        return Song(id: music.song, track: track)
    }
}

extension PostMusic {
    init(_ song: Song) {
        self.init(song: song.id, start: song.start, words: !song.lines.isEmpty,
                  track: song.online ? OnlineTrack(title: song.title, artist: song.artist,
                                                   link: String(song.link.dropFirst("https://audius.co".count)),
                                                   length: song.length) : nil,
                  sound: song.owner.map { PersonSound(title: song.title, artist: song.artist, owner: $0, length: song.length) })
    }
}

/// The open catalogue of Audius. Nothing of it is kept: a song is streamed from them each time it is heard.
enum Audius {
    static let genres = ["Pop", "Hip-Hop/Rap", "R&B/Soul", "Electronic", "House", "Rock", "Latin", "Lo-Fi"]

    private static func url(_ path: String, _ query: [URLQueryItem] = []) -> URL {
        var parts = URLComponents(string: "https://api.audius.co/v1/tracks/" + path)!
        parts.queryItems = query + [URLQueryItem(name: "app_name", value: "Trendy")]
        return parts.url!
    }

    static func stream(_ id: String) -> URL { url(id + "/stream") }

    /// What people listen to this month, or what answers the words.
    static func songs(_ words: String, genre: String?) async throws -> [Song] {
        var query = [URLQueryItem(name: "limit", value: "100")]
        if let genre { query.append(URLQueryItem(name: "genre", value: genre)) }
        query.append(words.isEmpty ? URLQueryItem(name: "time", value: "month") : URLQueryItem(name: "query", value: words))
        var request = URLRequest(url: url(words.isEmpty ? "trending" : "search", query))
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let answer = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = answer["data"] as? [[String: Any]] else { throw URLError(.badServerResponse) }
        var seen = Set<String>()
        return items.compactMap { Song(audius: $0) }.filter { seen.insert($0.id).inserted }
    }
}

extension Song {
    var url: URL? { online ? Audius.stream(id) : Bundle.main.url(forResource: id, withExtension: "m4a") }
}

/// The sound of a song, from the app or from the net.
@MainActor
private enum Voice {
    case file(AVAudioPlayer)
    case stream(AVPlayer)

    init?(_ song: Song) {
        if song.owner != nil {
            // Loaded beforehand (see MusicPlayer.play). A short sound goes round by itself, without a gap.
            guard let data = SoundFiles.ready(song.id), let player = try? AVAudioPlayer(data: data) else { return nil }
            player.numberOfLoops = -1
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
    private var player: Voice?
    private var loop: Task<Void, Never>?

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil,
                                               queue: .main) { _ in
            Task { @MainActor in MusicPlayer.shared.stop() }
        }
    }

    /// Where in the song it is right now.
    var time: Double { player?.time ?? start }

    func play(_ song: Song, from start: Double, for owner: String) {
        let start = song.clamped(start)
        if self.owner == owner, self.song == song, self.start == start, player?.isPlaying == true { return }
        if let maker = song.owner, SoundFiles.ready(song.id) == nil {
            // Already on its way for the same listener.
            if self.owner == owner, self.song == song, player == nil { return }
            loop?.cancel()
            player?.stop()
            player = nil
            self.song = song
            self.start = start
            self.owner = owner
            loop = Task {
                let data = try? await SoundFiles.load(song.id, owner: maker)
                guard !Task.isCancelled else { return }
                if data == nil { stop(for: owner) } else { play(song, from: start, for: owner) }
            }
            return
        }
        guard let next = Voice(song) else { return }
        loop?.cancel()
        player?.stop()
        // Somebody asked to hear it, so the silent switch does not hush it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        next.seek(start)
        next.volume(0, over: 0)
        guard next.play() else { return }
        next.volume(0.9, over: 0.25)
        player = next
        self.song = song
        self.start = start
        self.owner = owner
        loop = Task {
            var waited = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                let place = next.time
                // A call or another app can stop the sound; the sign on the card then has to say so.
                guard next.isPlaying else { stop(for: owner); return }
                // A song that does not come, for want of the net or because its author took it away.
                waited = next.isWaiting ? waited + 1 : 0
                guard waited < 150 else { stop(for: owner); return }
                if song.owner == nil, place >= start + Song.clip - 0.3 {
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

/// The song of a post on its card: title and performer, and a tap to hear it or to stop it.
struct MusicChip: View {
    let song: Song
    let start: Double
    let owner: String
    @ObservedObject private var player = MusicPlayer.shared

    var body: some View {
        let playing = player.owner == owner
        Button {
            // The song is the sound of the post: turned on here, the next posts are heard as well.
            FilmStage.shared.loud = !playing
            if playing { player.stop(for: owner) } else { player.play(song, from: start, for: owner) }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: playing ? "waveform" : "music.note")
                    .symbolEffect(.variableColor.iterative, isActive: playing)
                    .frame(width: 16)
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
                else if let song = SongBook.song(music) { MusicPlayer.shared.play(song, from: music.start, for: post.id) }
            }
    }
}

/// The words of the song over the photo, line after line as they are sung.
struct RunningWords: View {
    let owner: String
    /// Smaller on the small picture of the studio, so that the words keep the place they will have on the post.
    var size: CGFloat = 20
    @ObservedObject private var player = MusicPlayer.shared

    var body: some View {
        if player.owner == owner, let song = player.song {
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let line = song.line(at: player.time)
                ZStack {
                    if let line {
                        Text(verbatim: line.text)
                            .font(.system(size: size, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black.opacity(0.7), radius: 5, y: 1)
                            .id(line.at)
                            .transition(.asymmetric(insertion: .scale(scale: 0.86).combined(with: .opacity),
                                                    removal: .opacity))
                    }
                }
                .frame(maxWidth: .infinity)
                .animation(.snappy(duration: 0.25), value: line?.at)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
