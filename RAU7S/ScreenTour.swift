#if DEBUG
import AVFoundation
import CoreImage
import FirebaseAuth
import SwiftUI

/// Opens one screen straight after the launch, for the pictures that tools/screens.sh takes in the simulator.
/// Debug builds only: the app in TestFlight has none of this.
enum ScreenTour {
    private static let environment = ProcessInfo.processInfo.environment
    static var screen: String? { environment["TOUR_SCREEN"] }

    /// Signs the test account in when the script gives one and nobody is signed in yet.
    @MainActor static func signIn(_ session: AppSession) async {
        guard screen != nil, let email = environment["TOUR_EMAIL"], let password = environment["TOUR_PASSWORD"] else { return }
        try? await Task.sleep(for: .seconds(1.5))
        guard Auth.auth().currentUser == nil else { return }
        do { try await session.signIn(email: email, password: password) }
        catch { print("TOUR sign-in failed: \(error.localizedDescription)") }
    }
}

extension ScreenTour {
    private static let making = Task { try await make() }

    /// A film for the pictures, since the simulator has no camera: sample pictures with a song under them, sent the whole way
    /// through the studio. What came out of it is written down for tools/screens.sh.
    static func film() async throws -> Data { try await making.value }

    private static func make() async throws -> Data {
        let context = CIContext()
        let pool = FramePool(.master)
        let pictures = (0...4).compactMap { index -> CVPixelBuffer? in
            guard let url = Bundle.main.url(forResource: "coast\(index)", withExtension: "jpg"),
                  let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { return nil }
            let unit = min(image.extent.width / 4, image.extent.height / 5)
            let crop = CGRect(x: image.extent.midX - 2 * unit, y: image.extent.midY - 2.5 * unit, width: 4 * unit, height: 5 * unit)
            return pool.draw(image, crop: crop, with: context)
        }
        guard pictures.count == 5, let song = SongBook.all.first?.url else { throw LibraryError.incomplete }
        let mute = FilmFile.newURL(), whole = FilmFile.newURL()
        let take = LiveTake(samples: (0..<90).map { .init(frame: pictures[($0 / 9) % 5], time: Double($0) / 30) })
        try await LiveEncoder.encode(take, as: .master).write(to: mute)
        let mix = AVMutableComposition()
        let span = CMTimeRange(start: .zero, duration: CMTime(value: 3, timescale: 1))
        for (url, kind) in [(mute, AVMediaType.video), (song, .audio)] {
            guard let track = try await AVURLAsset(url: url).loadTracks(withMediaType: kind).first else { continue }
            try mix.addMutableTrack(withMediaType: kind, preferredTrackID: kCMPersistentTrackID_Invalid)?
                .insertTimeRange(span, of: track, at: .zero)
        }
        guard let export = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetPassthrough) else { throw LibraryError.incomplete }
        export.outputURL = whole
        export.outputFileType = .mp4
        await export.export()
        guard export.status == .completed else { throw export.error ?? LibraryError.incomplete }
        var look = PhotoAdjustments()
        look.look = .chrome
        look.grain = 0.3
        let began = Date()
        let film = try await FilmRenderer.render(FilmRecipe(film: FilmFile(url: whole, length: 3, sound: true), adjustments: look,
                                                           overlay: nil, keepsSound: true)) { _ in }
        let seconds = Date().timeIntervalSince(began)
        let result = FilmFile.newURL()
        try film.data.write(to: result)
        let asset = AVURLAsset(url: result)
        let pictureTracks = try await asset.loadTracks(withMediaType: .video)
        let soundTracks = try await asset.loadTracks(withMediaType: .audio)
        let size = try await pictureTracks.first?.load(.naturalSize) ?? .zero
        let sound = try await soundTracks.first?.load(.timeRange).duration.seconds ?? 0
        let line = "film \(film.data.count / 1024) kB, \(film.length) s, \(Int(size.width))x\(Int(size.height)), sound \(sound) s, made in \(seconds) s"
        if let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? line.write(to: folder.appendingPathComponent("probe.txt"), atomically: true, encoding: .utf8)
        }
        return film.data
    }
}

/// The screens that no route leads to are shown on their own.
struct TourPage: View {
    let name: String

    @ViewBuilder var body: some View {
        switch name {
        case "settings": NavigationStack { SettingsView() }
        case "notifications": NavigationStack { NotificationsView() }
        default: EmptyView()
        }
    }

    static func covers(_ name: String?) -> Bool { name == "settings" || name == "notifications" }
}
#endif
