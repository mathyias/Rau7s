import AVFoundation
import SwiftUI

/// The recording around the shutter, played once over the photo: it fades in over it, moves, and gives the photo back.
struct LivePlayer: View {
    enum Source {
        /// In Storage; whether the viewer may have it is decided by the Storage rules.
        case remote(URL)
        /// Just recorded, not published yet; perhaps still being written.
        case recording(Task<Data, Error>)
    }

    let source: Source
    var fill = true
    /// The moment around a film, not around a photo.
    var film = false
    /// Where the bar with the time left stands; nil for none.
    var bar: MomentBar.Place? = .bottom
    let end: () -> Void
    @State private var player: AVPlayer?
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
                MomentBar(length: length, split: MomentSpan.split(of: length, film: film), film: film, place: bar) {
                    player.currentTime().seconds
                }
                .opacity(showing ? 1 : 0)
            }
            // Mostly it is there at once and nothing is seen of the waiting.
            if !showing && !ending { PatientLoader() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .sensoryFeedback(.impact(weight: .light), trigger: showing) { _, now in now }
        .task { await play() }
    }

    private func play() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("live-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            let data: Data
            switch source {
            case .remote(let url): data = try await MediaLoader.data(url)
            case .recording(let task): data = try await task.value
            }
            try data.write(to: file)
            let item = AVPlayerItem(url: file)
            let length = try await item.asset.load(.duration).seconds
            self.length = length
            let player = AVPlayer(playerItem: item)
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            self.player = player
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
        // Let go before the end: whoever holds the photo again must not be stopped by this one.
        if !Task.isCancelled { end() }
    }
}

/// Says that this is the moment and not the picture itself, whether it is the part before or after, and how much is left.
struct MomentBar: View {
    enum Place: Equatable {
        case bottom
        /// Below what already stands at the top of the picture.
        case top(CGFloat)
    }

    let length: Double
    /// Where the part before ends; nil for the old moments made of frames.
    let split: Double?
    var film = false
    let place: Place
    let position: () -> Double

    var body: some View {
        TimelineView(.animation) { _ in
            let at = position()
            let now = at.isFinite ? min(max(0, at), length) : 0
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    Wordmark().frame(width: 40, height: 10)
                    if let split {
                        Text(title(before: now < split)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                    Text("\(Int((length - now).rounded(.up))) s").monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                GeometryReader { proxy in
                    if let split, split > 0, split < length {
                        let room = proxy.size.width - 4
                        HStack(spacing: 4) {
                            track(now / split).frame(width: room * split / length)
                            track((now - split) / (length - split))
                        }
                    } else {
                        track(now / length)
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

    private func title(before: Bool) -> LocalizedStringKey {
        if film { return before ? "Przed filmem" : "Po filmie" }
        return before ? "Przed zdjęciem" : "Po zdjęciu"
    }

    private func track(_ share: Double) -> some View {
        GeometryReader { proxy in
            Capsule().fill(.white.opacity(0.3))
                .overlay(alignment: .leading) {
                    Capsule().fill(Color.brand).frame(width: proxy.size.width * min(max(0, share), 1))
                }
        }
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
