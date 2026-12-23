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
    let end: () -> Void
    @State private var player: AVPlayer?
    @State private var showing = false
    @State private var ending = false

    var body: some View {
        ZStack {
            if let player {
                // Shown only once there is a picture in it, so the photo never blinks.
                PlayerSurface(player: player, fill: fill) { withAnimation(.easeOut(duration: 0.18)) { showing = true } }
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

private struct PlayerSurface: UIViewRepresentable {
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
