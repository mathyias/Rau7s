import AVFoundation
import CoreTransferable
import SwiftUI

/// Which film of the feed plays, and whether films are heard. One at a time: the post the feed has come to rest on.
@MainActor
final class FilmStage: ObservableObject {
    static let shared = FilmStage()
    /// The post on which the feed rests, with the key of its page (FeedFocus), or nil while it moves or is out of sight.
    @Published private(set) var current: String?
    /// Films start without sound. Once somebody turns it on it stays on, until they turn it off or leave the app.
    @Published var loud = false
    /// Something covers everything, like the camera.
    @Published private(set) var covered = false

    func show(_ id: String?) { if current != id { current = id } }
    func cover(_ on: Bool) { if covered != on { covered = on } }
}

/// How the app uses the speaker. A film without sound must not stop the music somebody listens to in another app.
@MainActor
enum Speaker {
    static func quiet() {
        guard MusicPlayer.shared.owner == nil else { return }
        let session = AVAudioSession.sharedInstance()
        if session.category != .ambient { try? session.setCategory(.ambient, options: .mixWithOthers) }
    }

    /// Asked for by a tap, so the silent switch does not hush it.
    static func loud() {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback { try? session.setCategory(.playback, mode: .default) }
        try? session.setActive(true)
    }
}

/// A film in a file that goes round and round.
@MainActor
final class FilmLoop {
    let player: AVPlayer
    let item: AVPlayerItem
    private var watch: NSObjectProtocol?

    init(_ url: URL) {
        item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .none
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        self.player = player
        watch = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item,
                                                       queue: .main) { [weak player] _ in
            player?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    deinit { if let watch { NotificationCenter.default.removeObserver(watch) } }
}

/// The film of a post, over its first picture. It is fetched only once its turn has come, and let go when it leaves the
/// screen.
struct FilmPlayer: View {
    let post: Post
    let film: PostFilm
    let url: URL
    let fill: Bool
    /// The post whose card this is: the film's own, or the one it answers in a shared moment. Only the first one is heard.
    let card: String
    /// The card on the page it is on, as FilmStage calls it.
    let key: String
    /// On a page of its own it does not wait for the feed to stop at it.
    let alone: Bool
    /// The moment before and after is being looked at.
    let held: Bool

    @ObservedObject private var stage = FilmStage.shared
    @Environment(\.scenePhase) private var scene
    @State private var loop: FilmLoop?
    @State private var file: URL?
    @State private var showing = false
    @State private var failed = false
    @State private var visible = false

    private var active: Bool {
        visible && !stage.covered && scene == .active && (alone || stage.current == key)
    }
    private var heard: Bool { stage.loud && film.sound && post.music == nil && card == post.id }

    var body: some View {
        ZStack {
            if let loop {
                PlayerSurface(player: loop.player, fill: fill) { showing = true }
                    .opacity(showing ? 1 : 0)
            }
            if active, !showing, !failed { PatientLoader() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { visible = true }
        .onDisappear {
            visible = false
            loop?.player.pause()
            loop = nil
            showing = false
            if let file { try? FileManager.default.removeItem(at: file) }
            file = nil
        }
        .task(id: active) {
            guard active else { return }
            await load()
            if !Task.isCancelled { begin() }
        }
        .onChange(of: active) { _, now in if !now { loop?.player.pause() } }
        .onChange(of: held) { _, now in
            if now { loop?.player.pause() } else if active { begin() }
        }
        .onChange(of: heard) { if active, !held { begin() } }
    }

    private func load() async {
        guard loop == nil else { return }
        failed = false
        do {
            let data = try await MediaLoader.data(url)
            try Task.checkCancellation()
            let place = FileManager.default.temporaryDirectory.appendingPathComponent("play-\(UUID().uuidString).mp4")
            try await Task.detached { try data.write(to: place) }.value
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: place)
                return
            }
            file = place
            loop = FilmLoop(place)
        } catch {
            // The first picture stays; the next time the feed stops here it is tried again.
            if !Task.isCancelled { failed = true }
        }
    }

    private func begin() {
        guard let loop, active, !held else { return }
        if heard { Speaker.loud() } else { Speaker.quiet() }
        loop.player.isMuted = !heard
        loop.player.play()
        // A song belongs to the film as its sound does, so it is heard together with the others.
        if stage.loud, card == post.id, let music = post.music, let song = SongBook.song(music.song) {
            MusicPlayer.shared.play(song, from: music.start, for: post.id)
        }
    }
}

/// Turns the sound of films on and off, on a film that has some.
struct FilmSoundButton: View {
    @ObservedObject private var stage = FilmStage.shared

    var body: some View {
        Button { stage.loud.toggle() } label: {
            Image(systemName: stage.loud ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 34)
                .background(.black.opacity(0.42), in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.8) }
                .padding(5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stage.loud ? LocalizedStringKey("Wycisz film") : LocalizedStringKey("Włącz dźwięk filmu"))
    }
}

/// The published film, handed over to another app as a file.
struct SharedFilm: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .mpeg4Movie) { film in
            let data = try await MediaLoader.data(film.url)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("RAULS-\(UUID().uuidString).mp4")
            try data.write(to: file)
            return SentTransferredFile(file)
        }
    }
}

/// The film in the studio, with the filter being tried on.
struct StudioFilm: View {
    let film: FilmFile
    let adjustments: PhotoAdjustments
    let heard: Bool
    let paused: Bool
    @Environment(\.scenePhase) private var scene
    @State private var loop: FilmLoop?
    @State private var showing = false

    var body: some View {
        ZStack {
            if let loop {
                PlayerSurface(player: loop.player, fill: true) { showing = true }.opacity(showing ? 1 : 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            if loop == nil { loop = FilmLoop(film.url) }
            run()
        }
        .onDisappear { loop?.player.pause() }
        .onChange(of: heard) { run() }
        .onChange(of: paused) { run() }
        .onChange(of: scene) { run() }
        .task(id: adjustments) {
            // A slider that is still moving is waited for.
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled, let item = loop?.item else { return }
            let settings = adjustments
            guard settings != PhotoAdjustments() else { item.videoComposition = nil; return }
            let composition = try? await AVMutableVideoComposition.videoComposition(with: item.asset) { request in
                let frame = Int((request.compositionTime.seconds * 30).rounded())
                request.finish(with: settings.apply(to: request.sourceImage, frame: frame), context: nil)
            }
            if !Task.isCancelled, let composition { item.videoComposition = composition }
        }
    }

    private func run() {
        guard let player = loop?.player else { return }
        guard !paused, scene == .active else { player.pause(); return }
        if heard { Speaker.loud() } else { Speaker.quiet() }
        player.isMuted = !heard
        player.play()
    }
}
