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

    /// A finger holds the picture: the film and its song wait where they are.
    @Published private(set) var held = false
    func hold(_ on: Bool) {
        if on { reel?.pause() }
        if held != on { held = on }
        MusicPlayer.shared.hold(on)
    }

    /// The film that plays now, for whoever shows how far it is.
    private weak var reel: AVPlayer?
    private var reelKey: String?
    func plays(_ player: AVPlayer?, as key: String?) { reel = player; reelKey = key }
    func reel(of key: String) -> AVPlayer? { reelKey == key ? reel : nil }

    /// Drops have a sound of their own: turned on there, the feed stays as quiet as it was.
    private var dropsLoud = false, feedLoud: Bool?
    func enterDrops() {
        guard feedLoud == nil else { return }
        feedLoud = loud
        loud = dropsLoud
    }
    func leaveDrops() {
        guard let before = feedLoud else { return }
        dropsLoud = loud
        feedLoud = nil
        loud = before
    }

    /// A page over the feed has the stage to itself. What the feed asks for meanwhile is kept for when it is gone.
    private var front: String?, behind: String?
    func take(_ key: String) { behind = current; front = key }
    func giveBack() { front = nil; show(behind) }

    func show(_ id: String?) {
        if let front, id?.hasPrefix(front) != true { behind = id; return }
        if current != id { current = id }
    }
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

/// The last films that went out of sight, stopped where they were: coming back to one from a page or another tab, it goes
/// on from there instead of being loaded anew.
@MainActor
enum FilmShelf {
    private static var kept: [(url: URL, loop: FilmLoop, file: URL)] = []

    static func put(_ loop: FilmLoop, _ file: URL, _ url: URL) {
        kept.append((url, loop, file))
        while kept.count > 3 { try? FileManager.default.removeItem(at: kept.removeFirst().file) }
    }

    static func take(_ url: URL) -> (loop: FilmLoop, file: URL)? {
        guard let index = kept.lastIndex(where: { $0.url == url }) else { return nil }
        let found = kept.remove(at: index)
        return (found.loop, found.file)
    }
}

/// The film of a post, over its first picture. It is fetched only once its turn has come, and let go when it leaves the
/// screen.
struct FilmPlayer: View {
    let post: Post
    let film: PostFilm
    let url: URL
    /// The post on the page it is on, as FilmStage calls it.
    let key: String
    /// For whom its song plays, see PhotoSong.
    var owner: String?
    /// It goes on from there instead of from its beginning.
    var from: CMTime?
    private var listener: String { owner ?? post.id }

    @ObservedObject private var stage = FilmStage.shared
    @Environment(\.scenePhase) private var scene
    @State private var loop: FilmLoop?
    @State private var file: URL?
    @State private var showing = false
    @State private var failed = false
    @State private var visible = false

    private var active: Bool {
        visible && !stage.covered && scene == .active && stage.current == key
    }
    private var heard: Bool { stage.loud && film.sound && post.music == nil }

    var body: some View {
        ZStack {
            if let loop {
                PlayerSurface(player: loop.player) { showing = true }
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
            if let loop, let file { FilmShelf.put(loop, file, url) }
            loop = nil
            showing = false
            file = nil
        }
        .task(id: active) {
            guard active else { return }
            await load()
            if !Task.isCancelled { begin() }
        }
        .onChange(of: active) { _, now in if !now { loop?.player.pause() } }
        // Also a song that lies on the film begins or stops there and then.
        .onChange(of: stage.loud) { _, loud in
            guard active else { return }
            if !loud { MusicPlayer.shared.stop(for: listener) }
            begin()
        }
        .onChange(of: stage.held) { _, held in
            guard active else { return }
            if held { loop?.player.pause() } else { loop?.player.play() }
        }
    }

    private func load() async {
        guard loop == nil else { return }
        failed = false
        if let kept = FilmShelf.take(url) {
            file = kept.file
            loop = kept.loop
            return
        }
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
            let made = FilmLoop(place)
            if let from { await made.player.seek(to: from) }
            loop = made
        } catch {
            // The first picture stays; the next time the feed stops here it is tried again.
            if !Task.isCancelled { failed = true }
        }
    }

    private func begin() {
        guard let loop, active else { return }
        if heard { Speaker.loud() } else { Speaker.quiet() }
        loop.player.isMuted = !heard
        stage.plays(loop.player, as: key)
        if !stage.held { loop.player.play() }
        // A song belongs to the film as its sound does, so it is heard together with the others.
        if stage.loud, let music = post.music, let song = SongBook.song(music) {
            MusicPlayer.shared.lie(on: loop.player, for: listener)
            MusicPlayer.shared.play(song, from: music.start, for: listener, span: music.span)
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
                .background(.black.opacity(0.42), in: Tile())
                .overlay { Tile().strokeBorder(.white.opacity(0.22), lineWidth: 0.8) }
                .padding(5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stage.loud ? LocalizedStringKey("Wycisz film") : LocalizedStringKey("Włącz dźwięk filmu"))
    }
}

/// The film in the studio, with the filter being tried on.
struct StudioFilm: View {
    let film: FilmFile
    let adjustments: PhotoAdjustments
    let heard: Bool
    let paused: Bool
    /// The song whose words stand behind the person of the film.
    var words: PostMusic?
    /// A finger tries on the next filter.
    var wipe: FilterWipe?
    var sliding = false
    @Environment(\.scenePhase) private var scene
    @State private var loop: FilmLoop?
    @State private var showing = false

    private struct Work: Equatable {
        let adjustments: PhotoAdjustments
        let words: PostMusic?
        let sliding: Bool
    }

    var body: some View {
        ZStack {
            if let loop {
                PlayerSurface(player: loop.player) { showing = true }.opacity(showing ? 1 : 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            if loop == nil { loop = FilmLoop(film.url) }
            if let player = loop?.player { MusicPlayer.shared.lie(on: player, for: SongPicker.owner) }
            run()
        }
        .onDisappear { loop?.player.pause() }
        .onChange(of: heard) { run() }
        .onChange(of: paused) { run() }
        .onChange(of: scene) { run() }
        .task(id: Work(adjustments: adjustments, words: words, sliding: sliding)) {
            // A slider that is still moving is waited for.
            if !sliding { try? await Task.sleep(for: .milliseconds(70)) }
            guard !Task.isCancelled, let item = loop?.item else { return }
            let settings = adjustments
            let behind = words.flatMap { WordsBehind($0) }
            let wipe = wipe, slides = sliding
            // The next filter stays over the picture until the frames themselves have it.
            guard slides || settings != PhotoAdjustments() || behind != nil else {
                item.videoComposition = nil
                wipe?.value = nil
                return
            }
            let composition = try? await AVMutableVideoComposition.videoComposition(with: item.asset) { request in
                let frame = Int((request.compositionTime.seconds * 30).rounded())
                var image = settings.apply(to: request.sourceImage, frame: frame)
                if let next = wipe?.value {
                    var other = settings
                    other.look = next.look
                    let all = request.sourceImage.extent
                    image = other.apply(to: request.sourceImage, frame: frame).cropped(to: FilterWipe.part(next.slide, of: all)).composited(over: image)
                }
                if let behind { image = behind.apply(to: image, source: request.sourceImage, at: request.compositionTime.seconds) }
                request.finish(with: image, context: nil)
            }
            if !Task.isCancelled, let composition {
                item.videoComposition = composition
                if !slides { wipe?.value = nil }
            }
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

/// Draws a player, and says when its first picture stands ready.
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let ready: () -> Void

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isUserInteractionEnabled = false
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        view.watch = view.playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async(execute: ready)
        }
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var watch: NSKeyValueObservation?
    }
}
