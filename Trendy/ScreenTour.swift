#if DEBUG
import AVFoundation
import CoreImage
import FirebaseAuth
import SwiftUI

/// Opens one screen straight after the launch, for the pictures that tools/screens.sh takes in the simulator.
/// Debug builds only: the app in TestFlight has none of this.
enum ScreenTour {
    private static let environment = ProcessInfo.processInfo.environment
    private static let asked = environment["TOUR_SCREEN"]
    /// For the website, asked for as "web-trend": a trend with nothing but the demo people and what they wrote.
    static let clean = asked?.hasPrefix("web-") == true
    /// The page moved down a little, to see what goes under its top.
    static let moved = asked?.hasSuffix("-down") == true
    /// Moved until the first picture of the page is just under its name.
    static let edged = asked?.hasSuffix("-edge") == true
    /// The island above the clock is as large as with music.
    static let squeezed = asked?.hasSuffix("-island") == true
    static let screen: String? = {
        guard let asked else { return nil }
        if clean { return String(asked.dropFirst(4)) }
        return moved || edged ? String(asked.dropLast(5)) : squeezed ? String(asked.dropLast(7)) : asked
    }()

    /// The account of the tour has no friends: on these screens the first people stand in for them.
    static let friendly = screen == "friendlist" || screen == "studio-stars"

    @MainActor static func move() async {
        if squeezed {
            try? await Task.sleep(for: .seconds(3))
            ClockColumn.shared.grows()
        }
        guard moved || edged else { return }
        try? await Task.sleep(for: .seconds(9))
        var lists: [UIScrollView] = []
        func look(_ view: UIView) {
            if let list = view as? UIScrollView, list.contentSize.height > list.bounds.height + 40, list.bounds.height > 200 { lists.append(list) }
            view.subviews.forEach(look)
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) { scene.windows.forEach(look) }
        for list in lists where list.window != nil {
            if edged {
                for _ in 0..<150 where TintsName.first > 50 {
                    list.contentOffset.y += 10
                    try? await Task.sleep(for: .milliseconds(30))
                }
                continue
            }
            let end = list.contentSize.height - list.bounds.height + list.adjustedContentInset.bottom
            list.setContentOffset(CGPoint(x: list.contentOffset.x, y: min(end, list.contentOffset.y + 130)), animated: true)
        }
    }
    /// The demo accounts were made with identifiers of their own.
    static func shows(_ author: String) -> Bool { !clean || author.hasPrefix("demo-") }
    /// Every post is a sample film.
    static var reel: Bool { screen == "reel" }

    /// A list of things to do has opened by itself.
    @MainActor static var posed = false
    /// Discover without what stands over the pictures.
    static var wall: Bool { screen == "discover-wall" }

    /// A song of Apple's catalogue; its sound is not fetched for the pictures.
    static let apple = PostMusic(song: "1", start: 4, words: true, apple: AppleTrack(
        title: "Tytuł piosenki", artist: "Wykonawca", preview: "https://audio-ssl.itunes.apple.com/x.m4a",
        cover: "https://is1-ssl.mzstatic.com/image/thumb/Music125/v4/a3/5f/07/a35f074c-a9cd-a148-3d05-5ec1988f6c99/20CRGIM24141.rgb.jpg/200x200bb.jpg",
        lyrics: "4.00 Pierwszy wers tej piosenki\n7.00 Drugi, trochę dłuższy wers\n10.00 I trzeci\n", shift: 45), style: .karaoke)

    /// The first posts are one trend.
    static var trend: Bool { clean || screen == "trend" || screen == "chance" || screen == "discover" || screen == "discover-wall" || screen == "trendpost" || screen == "trend-caption-long" }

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
        var said = ""
        let began = Date()
        func say(_ line: String) {
            said += String(format: "%.1f s: ", Date().timeIntervalSince(began)) + line + "; "
            guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
            try? said.write(to: folder.appendingPathComponent("probe.txt"), atomically: true, encoding: .utf8)
        }
        do { return try await produce(say) } catch {
            say("failed: \((error as NSError).domain) \((error as NSError).code) \((error as NSError).userInfo[NSUnderlyingErrorKey].map { "\($0)" } ?? "")")
            throw error
        }
    }

    private static func produce(_ say: (String) -> Void) async throws -> Data {
        say("begun")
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
        say("drawn")
        let mute = FilmFile.newURL(), whole = FilmFile.newURL()
        let take = LiveTake(samples: (0..<45).map { .init(frame: pictures[($0 / 9) % 5], time: Double($0) / 30) })
        try await LiveEncoder.encode(take, as: .master).write(to: mute)
        say("encoded")
        let mix = AVMutableComposition()
        var sources: [AVURLAsset] = []
        let span = CMTimeRange(start: .zero, duration: CMTime(value: 3, timescale: 2))
        for (url, kind) in [(mute, AVMediaType.video), (song, .audio)] {
            // A track does not keep its asset alive, and without it there is nothing to export.
            let asset = AVURLAsset(url: url)
            sources.append(asset)
            guard let track = try await asset.loadTracks(withMediaType: kind).first else { continue }
            try mix.addMutableTrack(withMediaType: kind, preferredTrackID: kCMPersistentTrackID_Invalid)?
                .insertTimeRange(span, of: track, at: .zero)
        }
        guard let export = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetPassthrough) else { throw LibraryError.incomplete }
        export.outputURL = whole
        export.outputFileType = .mp4
        await export.export()
        withExtendedLifetime(sources) {}
        guard export.status == .completed else { throw export.error ?? LibraryError.incomplete }
        say("mixed")
        var look = PhotoAdjustments()
        look.look = .chrome
        look.grain = 0.3
        let film = try await FilmRenderer.render(FilmRecipe(film: FilmFile(url: whole, length: 1.5, sound: true), adjustments: look,
                                                           overlay: nil, keepsSound: true)) { _ in }
        let result = FilmFile.newURL()
        try film.data.write(to: result)
        let asset = AVURLAsset(url: result)
        let pictureTracks = try await asset.loadTracks(withMediaType: .video)
        let soundTracks = try await asset.loadTracks(withMediaType: .audio)
        let size = try await pictureTracks.first?.load(.naturalSize) ?? .zero
        let sound = try await soundTracks.first?.load(.timeRange).duration.seconds ?? 0
        say("film \(film.data.count / 1024) kB, \(film.length) s, \(Int(size.width))x\(Int(size.height)), sound \(sound) s, done")
        return film.data
    }
}

/// The screens that no route leads to are shown on their own.
struct TourPage: View {
    let name: String

    @ViewBuilder var body: some View {
        switch name {
        case "plus", "plus-have": NavigationStack { PlusPage() }
        case "settings": NavigationStack { SettingsView() }
        case "privacy", "privacymenu": NavigationStack { PrivacySettings() }
        case "notifications": NavigationStack { NotificationsView() }
        case "friendlist": OwnFriends()
        case "pushsettings", "pushmenu": NavigationStack { NotificationSettings() }
        case "security": NavigationStack { SecuritySettings() }
        case "nick": NavigationStack { NickEditor(nick: "trendy.fan") }
        case "verify", "verify-form", "verify-mine", "verify-have": NavigationStack { VerificationPage() }
        case "account": NavigationStack { AccountSettings() }
        case "appearance": NavigationStack { AppearanceSettings() }
        case "editprofile": NavigationStack { EditorPage() }
        case "credits": NavigationStack { SongCredits() }
        case "crop": AvatarCropView(image: Self.drawing) { _ in }
        case "island": islands
        case "rulers": Rulers()
        case "phonecopy": CopyPage()
        default: EmptyView()
        }
    }

    static func covers(_ name: String?) -> Bool { ["settings", "privacy", "privacymenu", "friendlist", "notifications", "pushsettings", "pushmenu", "account", "security", "nick", "plus", "plus-have", "verify", "verify-form", "verify-mine", "verify-have", "appearance", "editprofile", "credits", "crop", "island", "rulers", "phonecopy"].contains(name) }

    /// What the lock screen and the Dynamic Island show of a post and of a Drop on their way.
    private var islands: some View {
        let picture = Self.drawing.preparingThumbnail(of: CGSize(width: 96, height: 128))?.jpegData(compressionQuality: 0.5)
        let post = PublishAttributes(picture: picture), drop = PublishAttributes(drop: true, picture: picture)
        let going = PublishAttributes.ContentState(progress: 0.43, phase: .uploading)
        let done = PublishAttributes.ContentState(progress: 1, phase: .done), failed = PublishAttributes.ContentState(progress: 0.43, phase: .failed)
        return ScrollView {
            VStack(spacing: 10) {
                HStack(spacing: 60) {
                    PublishPicture(item: drop, state: going, size: 24)
                    PublishMark(state: going, size: 13)
                }
                .padding(.horizontal, 10).padding(.vertical, 6).background(.black, in: Capsule())
                ForEach(Array([(drop, going), (drop, done), (drop, failed), (post, going), (post, done)].enumerated()), id: \.offset) { _, one in
                    PublishBanner(item: one.0, state: one.1).background(.black, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
            }
            .frame(maxWidth: 380).padding(10)
        }
        .frame(maxWidth: .infinity).background(Color.gray)
    }

    /// What the system tells about the column of the clock.
    private struct Rulers: View {
        @ObservedObject private var clock = ClockColumn.shared

        var body: some View {
            Text(verbatim: "\(clock.measured) end \(clock.end) free \(clock.free)").font(.system(size: 15).monospaced())
                .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.canvas)
                .measuresRail()
        }
    }

    /// Something to crop.
    fileprivate static let drawing = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1200)).image { context in
        for row in 0..<8 {
            UIColor(hue: CGFloat(row) / 8, saturation: 0.5, brightness: 0.7, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: row * 150, width: 900, height: 150))
        }
    }

    /// A copy for the phone, made the whole way, and what is in the file: one moment of it and how long it is heard.
    private struct CopyPage: View {
        @EnvironmentObject private var store: SocialStore
        @State private var frame: UIImage?
        @State private var words = "…"

        var body: some View {
            VStack {
                if let frame { Image(uiImage: frame).resizable().scaledToFit() }
                Text(verbatim: words).font(.footnote)
            }
            .task {
                do {
                    guard let song = SongBook.all.first(where: { !$0.lines.isEmpty }), let data = TourPage.drawing.jpegData(compressionQuality: 0.9) else { return }
                    var music = PostMusic(song)
                    music.span = 6
                    music.style = .beat
                    let began = Date()
                    let made = try await PhoneCopy(ground: .photo(data), music: music, nick: store.nick(store.viewer)).make { _ in }
                    let took = Date().timeIntervalSince(began), asset = AVURLAsset(url: made.file)
                    let heard = try await asset.loadTracks(withMediaType: .audio).first?.load(.timeRange).duration.seconds ?? 0
                    let seen = try await asset.loadTracks(withMediaType: .video).first?.load(.timeRange).duration.seconds ?? 0
                    let generator = AVAssetImageGenerator(asset: asset)
                    frame = UIImage(cgImage: try await generator.image(at: CMTime(seconds: 3.2, preferredTimescale: 600)).image)
                    words = String(format: "film %.2f s, song %.2f s, made in %.1f s", seen, heard, took)
                } catch { words = "failed: \(error)" }
            }
        }
    }

    private struct OwnFriends: View {
        @EnvironmentObject private var store: SocialStore
        var body: some View { NavigationStack { FriendsPage(person: store.viewer) } }
    }

    private struct EditorPage: View {
        @EnvironmentObject private var store: SocialStore
        var body: some View {
            ProfileEditor(name: store.name(store.viewer), bio: Bio.fitted(String(repeating: "Zdjęcia, góry i dobra kawa. ", count: 8)), avatarPostID: store.avatarPostID(store.viewer))
        }
    }
}
#endif
