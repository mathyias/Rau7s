import AVFoundation
import SwiftUI

/// The recording around the shutter, played once over the photo: it fades in over it, moves, and gives the photo back.
struct LivePlayer: View {
    enum Source {
        /// In Storage; whether the viewer may have it is decided by the Storage rules.
        case remote(URL)
        /// Just recorded, not published yet.
        case local(Data)
    }

    let source: Source
    var fill = true
    let end: () -> Void
    @State private var player: AVPlayer?
    @State private var showing = false

    var body: some View {
        ZStack {
            if let player {
                PlayerSurface(player: player, fill: fill).opacity(showing ? 1 : 0)
            } else {
                ProgressView().tint(.white).padding(14).background(.black.opacity(0.4), in: Circle())
            }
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
            case .local(let bytes): data = bytes
            }
            try data.write(to: file)
            let item = AVPlayerItem(url: file)
            let length = try await item.asset.load(.duration).seconds
            let player = AVPlayer(playerItem: item)
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            self.player = player
            withAnimation(.easeOut(duration: 0.18)) { showing = true }
            player.play()
            // Asking the player where it is also covers a player that never starts: it gets two seconds more.
            let limit = Date().addingTimeInterval(length + 2)
            while player.currentTime().seconds < length - 0.06, Date() < limit {
                try await Task.sleep(for: .milliseconds(40))
            }
            withAnimation(.easeOut(duration: 0.25)) { showing = false }
            try await Task.sleep(for: .milliseconds(250))
        } catch {}
        player?.pause()
        player = nil
        end()
    }
}

private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let fill: Bool

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isUserInteractionEnabled = false
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
