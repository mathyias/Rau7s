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

extension Song {
    var url: URL? { Bundle.main.url(forResource: id, withExtension: "m4a") }
}

/// Plays the fragment of one song at a time, round and round, and knows for whom (a post, the editor). Nothing starts
/// by itself: it takes a tap on the song, a held photo, or a film once the sound of films has been turned on.
@MainActor
final class MusicPlayer: ObservableObject {
    static let shared = MusicPlayer()

    @Published private(set) var owner: String?
    private(set) var song: Song?
    private var start = 0.0
    private var player: AVAudioPlayer?
    private var loop: Task<Void, Never>?

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil,
                                               queue: .main) { _ in
            Task { @MainActor in MusicPlayer.shared.stop() }
        }
    }

    /// Where in the song it is right now.
    var time: Double { player?.currentTime ?? start }

    func play(_ song: Song, from start: Double, for owner: String) {
        let start = song.clamped(start)
        if self.owner == owner, self.song == song, self.start == start, player?.isPlaying == true { return }
        guard let url = song.url, let next = try? AVAudioPlayer(contentsOf: url) else { return }
        loop?.cancel()
        player?.stop()
        // Somebody asked to hear it, so the silent switch does not hush it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        next.currentTime = start
        next.volume = 0
        guard next.play() else { return }
        next.setVolume(0.9, fadeDuration: 0.25)
        player = next
        self.song = song
        self.start = start
        self.owner = owner
        loop = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                let place = next.currentTime
                // A call or another app can stop the sound; the sign on the card then has to say so.
                guard next.isPlaying else { stop(for: owner); return }
                if place >= start + Song.clip - 0.3 {
                    next.setVolume(0, fadeDuration: 0.25)
                    try? await Task.sleep(for: .milliseconds(260))
                    guard !Task.isCancelled else { return }
                    next.currentTime = start
                    next.setVolume(0.9, fadeDuration: 0.25)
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
        ending?.setVolume(0, fadeDuration: 0.2)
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
    /// On a film the song is its sound: turned on here, the next films are heard as well.
    var film = false
    @ObservedObject private var player = MusicPlayer.shared

    var body: some View {
        let playing = player.owner == owner
        Button {
            if film { FilmStage.shared.loud = !playing }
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
            .background(.black.opacity(0.42), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.8) }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(playing ? LocalizedStringKey("Zatrzymaj muzykę") : LocalizedStringKey("Odtwórz muzykę"))
        .accessibilityValue("\(song.title), \(song.artist)")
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
