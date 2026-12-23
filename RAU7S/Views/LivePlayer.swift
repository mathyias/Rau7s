import AVFoundation
import SwiftUI

/// The recording around the shutter, played once over the photo: it fades in over it, moves, and gives the photo back.
/// Around a film it plays together with the film, in one piece.
struct LivePlayer: View {
    enum Source {
        /// In Storage; whether the viewer may have it is decided by the Storage rules.
        case remote(URL)
        /// Just recorded, not published yet; perhaps still being written.
        case recording(Task<Data, Error>)
    }

    /// The film that belongs between the two halves of the recording.
    struct Middle {
        let url: URL
        /// Whether it has sound that belongs to it.
        let sound: Bool
        /// In the studio it is heard at once, in the feed only when the sound of films is on.
        var studio = false
        /// What the studio has done to it so far; a published one has it all in the file.
        var adjustments = PhotoAdjustments()
        var overlay: CGImage?
    }

    let source: Source
    var fill = true
    var film: Middle?
    /// Where the bar with the time left stands; nil for none.
    var bar: MomentBar.Place? = .bottom
    let end: () -> Void
    @State private var player: AVPlayer?
    @ObservedObject private var stage = FilmStage.shared
    @State private var extended: ExtendedFilm?
    @State private var showing = false
    @State private var ending = false
    @State private var length = 0.0

    var body: some View {
        ZStack {
            if let player {
                // Shown only once there is a picture in it, so the photo never blinks.
                PlayerSurface(player: player, fill: fill) { withAnimation(.easeOut(duration: 0.18)) { showing = true } }
                    .opacity(showing ? 1 : 0)
            }
            if let player, let bar, length > 0 {
                MomentBar(length: length, place: bar) { player.currentTime().seconds }
                    .opacity(showing ? 1 : 0)
            }
            // Mostly it is there at once and nothing is seen of the waiting.
            if !showing && !ending { PatientLoader() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .sensoryFeedback(.impact(weight: .light), trigger: showing) { _, now in now }
        .onChange(of: heard) { _, now in hear(now) }
        .task { await play() }
    }

    private var heard: Bool { film.map { $0.sound && ($0.studio || stage.loud) } ?? false }

    private func hear(_ on: Bool) {
        guard film != nil, let player else { return }
        if on { Speaker.loud() } else { Speaker.quiet() }
        player.isMuted = !on
    }

    private func play() async {
        let folder = FileManager.default.temporaryDirectory
        let file = folder.appendingPathComponent("live-\(UUID().uuidString).mp4")
        let second = folder.appendingPathComponent("live-\(UUID().uuidString).mp4")
        defer { for url in [file, second] { try? FileManager.default.removeItem(at: url) } }
        do {
            let data: Data
            switch source {
            case .remote(let url): data = try await MediaLoader.data(url)
            case .recording(let task): data = try await task.value
            }
            try data.write(to: file)
            let item: AVPlayerItem
            if let film {
                var middle = film.url
                if !middle.isFileURL {
                    let data = try await MediaLoader.data(film.url)
                    try await Task.detached { try data.write(to: second) }.value
                    middle = second
                }
                let whole = try await ExtendedFilm(moment: file, film: middle, adjustments: film.adjustments, overlay: film.overlay)
                extended = whole
                item = whole.item
                length = whole.length
            } else {
                item = AVPlayerItem(url: file)
                length = try await item.asset.load(.duration).seconds
            }
            try Task.checkCancellation()
            let player = AVPlayer(playerItem: item)
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            self.player = player
            hear(heard)
            player.play()
            // Asking the player where it is also covers a player that never starts: it gets two seconds more.
            let limit = Date().addingTimeInterval(length + 2)
            while player.currentTime().seconds < length - 0.06, Date() < limit {
                try await Task.sleep(for: .milliseconds(40))
            }
            ending = true
            withAnimation(.easeOut(duration: 0.25)) { showing = false }
            try await Task.sleep(for: .milliseconds(250))
        } catch {}
        player?.pause()
        player = nil
        extended = nil
        // Let go before the end: whoever holds the photo again must not be stopped by this one.
        if !Task.isCancelled { end() }
    }
}

/// Says that this is RAULS and not the post itself, and how much of it is left.
struct MomentBar: View {
    enum Place: Equatable {
        case bottom
        /// Below what already stands at the top of the picture.
        case top(CGFloat)
    }

    let length: Double
    let place: Place
    let position: () -> Double

    var body: some View {
        TimelineView(.animation) { _ in
            let at = position()
            let now = at.isFinite ? min(max(0, at), length) : 0
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    Wordmark().frame(width: 40, height: 10)
                    Spacer(minLength: 0)
                    Text("\(Int((length - now).rounded(.up))) s").monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                Capsule().fill(.white.opacity(0.3))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule().fill(Color.brand).frame(width: length > 0 ? proxy.size.width * now / length : 0)
                        }
                    }
                    .frame(height: 4)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(maxWidth: 420)
        .padding(.horizontal, 12)
        .padding(place == .bottom ? .bottom : .top, inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place == .bottom ? .bottom : .top)
    }

    private var inset: CGFloat {
        if case .top(let inset) = place { return inset }
        return 12
    }
}

struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let fill: Bool
    /// Called when the first picture of the recording stands ready.
    let ready: () -> Void

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isUserInteractionEnabled = false
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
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
