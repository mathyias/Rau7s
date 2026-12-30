import AVFoundation
import Photos
import SwiftUI

/// A post, or what is being made in the studio, as one file outside the app: a picture, or a film once there is a song on it
/// or something in it moves. The song and its words are then a part of the file, and in the corner stands whose it is.
@MainActor
struct PhoneCopy {
    enum Ground {
        case photo(Data)
        case film(FilmRecipe)
    }
    let ground: Ground
    var music: PostMusic?
    /// The nickname beside the sign of the app; nil leaves the file without either.
    let nick: String?
    /// Files that were made only for this copy.
    var spare: [URL] = []

    /// The sign goes away with Trendy+, but only from what one has made.
    static func nick(_ store: SocialStore, author: Person) -> String? {
        author == store.viewer && TrendyPlus.shared.active ? nil : store.nick(author)
    }

    static func of(_ post: Post, _ store: SocialStore) async throws -> PhoneCopy {
        let nick = nick(store, author: post.author)
        if post.film != nil {
            guard let link = store.filmFile(post) else { throw LibraryError.incomplete }
            let data = try await MediaLoader.data(link), file = FilmFile.newURL()
            try await Task.detached { try data.write(to: file) }.value
            let film = FilmFile(url: file, length: post.film?.length ?? 0, sound: post.film?.sound == true)
            return PhoneCopy(ground: .film(FilmRecipe(film: film, adjustments: PhotoAdjustments(), overlay: nil, keepsSound: post.music == nil)),
                             music: post.music, nick: nick, spare: [file])
        }
        guard let link = store.photo(post) else { throw LibraryError.incomplete }
        return PhoneCopy(ground: .photo(try await MediaLoader.data(link)), music: post.music, nick: nick)
    }

    /// The finished file, which whoever asked for it throws away.
    func make(_ progress: @escaping @Sendable (Double) -> Void) async throws -> (file: URL, film: Bool) {
        let mark = nick.flatMap(PhoneMark.image), song = music.flatMap { SongBook.song($0) }
        var recipe: FilmRecipe, over = spare
        defer { for file in over { try? FileManager.default.removeItem(at: file) } }
        switch ground {
        case .film(let film): recipe = film
        case .photo(let data):
            guard let picture = UIImage(data: data)?.cgImage else { throw LibraryError.incomplete }
            guard let music, song != nil else {
                let file = Self.newFile("jpg")
                try await Task.detached { try Self.marked(picture, mark, data).write(to: file) }.value
                return (file, false)
            }
            let film = try await StillFilm.make(picture, length: music.span)
            over.append(film.url)
            recipe = FilmRecipe(film: film, adjustments: PhotoAdjustments(), overlay: nil, keepsSound: false)
        }
        recipe.master = true
        recipe.mark = mark
        if let music, music.words, song != nil { recipe.sung = SongFrames(music) }
        let film = try await FilmRenderer.render(recipe, progress: progress)
        let silent = Self.newFile("mp4")
        try await Task.detached { try film.data.write(to: silent) }.value
        guard let music, let song else { return (silent, true) }
        defer { try? FileManager.default.removeItem(at: silent) }
        return (try await Self.join(silent, with: song, music), true)
    }

    private static func newFile(_ kind: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Trendy-\(UUID().uuidString.prefix(8)).\(kind)")
    }

    private nonisolated static func marked(_ picture: CGImage, _ mark: CGImage?, _ data: Data) throws -> Data {
        guard let mark else { return data }
        let size = CGSize(width: picture.width, height: picture.height), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.95) { _ in
            UIImage(cgImage: picture).draw(in: CGRect(origin: .zero, size: size))
            let part = size.width / 1080, high = CGFloat(mark.height) * part
            UIImage(cgImage: mark).draw(in: CGRect(x: 0, y: size.height - high, width: CGFloat(mark.width) * part, height: high))
        }
    }

    // MARK: The song in the film

    /// First the sound alone, as long as the film and going round as in the app, then both together: the picture is not
    /// written once more.
    private static func join(_ film: URL, with song: Song, _ music: PostMusic) async throws -> URL {
        let source: URL, own: Bool
        if song.fetched {
            let data = song.owner != nil ? try await SoundFiles.load(song.id, owner: song.owner ?? "") : try await AppleMusic.load(song)
            source = newFile("m4a")
            own = true
            try data.write(to: source)
        } else if song.online, let link = song.url {
            let (data, response) = try await URLSession.shared.data(from: link)
            guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true else { throw URLError(.badServerResponse) }
            source = newFile("mp3")
            own = true
            try data.write(to: source)
        } else if let link = song.url {
            source = link
            own = false
        } else { throw LibraryError.incomplete }
        defer { if own { try? FileManager.default.removeItem(at: source) } }

        let picture = AVURLAsset(url: film), heard = AVURLAsset(url: source)
        let length = try await picture.load(.duration), whole = try await heard.load(.duration)
        guard let voice = try await heard.loadTracks(withMediaType: .audio).first,
              let frames = try await picture.loadTracks(withMediaType: .video).first, length.seconds > 0, whole.seconds > 0.2 else { throw LibraryError.incomplete }

        func stamp(_ time: Double) -> CMTime { CMTime(seconds: time, preferredTimescale: 44_100) }
        let sounds = AVMutableComposition()
        guard let line = sounds.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw LibraryError.incomplete }
        // A sound of somebody's own goes round whole, a song only in the part that was chosen.
        let span = song.fitting(music.span), start = song.clamped(music.start, span: span)
        let end = song.owner != nil ? whole.seconds : min(whole.seconds, start + span)
        var from = min(start, max(0, end - 0.2)), at = 0.0
        while at < length.seconds - 0.01 {
            let part = min(end - from, length.seconds - at)
            guard part > 0 else { break }
            try line.insertTimeRange(CMTimeRange(start: stamp(from), duration: stamp(part)), of: voice, at: stamp(at))
            at += part
            from = song.owner != nil ? 0 : start
        }
        let volume = AVMutableAudioMixInputParameters(track: line), mix = AVMutableAudioMix()
        volume.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: .zero, duration: stamp(0.2)))
        volume.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0,
                             timeRange: CMTimeRange(start: stamp(max(0.2, length.seconds - 0.4)), end: length))
        mix.inputParameters = [volume]
        let track = newFile("m4a")
        defer { try? FileManager.default.removeItem(at: track) }
        try await write(sounds, AVAssetExportPresetAppleM4A, to: track, .m4a, mix)

        let both = AVMutableComposition(), sound = AVURLAsset(url: track)
        guard let upper = both.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let lower = both.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
              let voices = try await sound.loadTracks(withMediaType: .audio).first else { throw LibraryError.incomplete }
        let heardFor = CMTimeMinimum(length, try await sound.load(.duration))
        try upper.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: frames, at: .zero)
        try lower.insertTimeRange(CMTimeRange(start: .zero, duration: heardFor), of: voices, at: .zero)
        let done = newFile("mp4")
        try await write(both, AVAssetExportPresetPassthrough, to: done, .mp4, nil)
        return done
    }

    private static func write(_ asset: AVAsset, _ preset: String, to file: URL, _ type: AVFileType, _ mix: AVAudioMix?) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw LibraryError.incomplete }
        session.outputURL = file
        session.outputFileType = type
        session.audioMix = mix
        await session.export()
        try Task.checkCancellation()
        guard session.status == .completed else { throw session.error ?? LibraryError.incomplete }
    }
}

/// The sign of the app and the nickname, as they stand in the lower corner of a picture 1080 points wide.
private struct PhoneMark: View {
    let nick: String

    var body: some View {
        HStack(spacing: 16) {
            TrendMark(height: 58)
            VStack(alignment: .leading, spacing: 2) {
                Wordmark().frame(height: 32)
                Text(verbatim: "@" + nick).font(.system(size: 27, weight: .semibold)).lineLimit(1)
            }
        }
        .foregroundStyle(.white.opacity(0.92))
        .shadow(color: .black.opacity(0.6), radius: 7, y: 1)
        .padding(38)
    }

    @MainActor static func image(_ nick: String) -> CGImage? {
        let renderer = ImageRenderer(content: PhoneMark(nick: nick).environment(\.dynamicTypeSize, .large))
        renderer.scale = 1
        return renderer.cgImage
    }
}

/// The words of a song exactly as the app shows them, drawn for each moment of a film.
final class SongFrames: @unchecked Sendable {
    private let music: PostMusic
    private var last: (tick: Int, picture: CIImage?)?
    /// How many times a second they change.
    private static let pace = 15.0

    init(_ music: PostMusic) { self.music = music }

    func picture(at time: Double) async -> CIImage? {
        let tick = Int(time * Self.pace)
        if let last, last.tick == tick { return last.picture }
        let picture = await draw(music.start + (Double(tick) / Self.pace).truncatingRemainder(dividingBy: max(1, music.span)))
        last = (tick, picture)
        return picture
    }

    @MainActor private func draw(_ now: Double) -> CIImage? {
        let renderer = ImageRenderer(content: SongWords(music: music, owner: "", now: now).frame(width: 360, height: 450)
            .environment(\.dynamicTypeSize, .large))
        renderer.scale = 3
        return renderer.cgImage.map { CIImage(cgImage: $0) }
    }
}

/// Makes a copy for the phone, one at a time, and shows how far it is on whatever page is on the screen.
@MainActor
final class PhoneSaver: ObservableObject {
    static let shared = PhoneSaver()
    enum State: Equatable { case working(Double), saved }
    @Published private(set) var state: State?
    @Published var problem: String?
    private var work: Task<Void, Never>?
    var busy: Bool { state != nil }

    /// Into the photos of the phone.
    func keep(_ copy: @escaping @MainActor () async throws -> PhoneCopy) {
        run(copy) { file, film in
            guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { throw Refused() }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: film ? .video : .photo, fileURL: file, options: nil)
            }
            try? FileManager.default.removeItem(at: file)
            self.state = .saved
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    /// To another app.
    func send(_ copy: @escaping @MainActor () async throws -> PhoneCopy) {
        run(copy) { file, _ in
            self.state = nil
            ShareSheet.show(file) { try? FileManager.default.removeItem(at: file) }
        }
    }

    func cancel() {
        work?.cancel()
        work = nil
        state = nil
    }

    private struct Refused: Error {}

    private func run(_ copy: @escaping @MainActor () async throws -> PhoneCopy, _ then: @escaping @MainActor (URL, Bool) async throws -> Void) {
        guard state == nil else { return }
        state = .working(0)
        work = Task {
            do {
                let made = try await copy().make { part in
                    Task { @MainActor in if case .working(let now) = self.state { self.state = .working(max(now, min(1, part))) } }
                }
                guard !Task.isCancelled else { try? FileManager.default.removeItem(at: made.file); return }
                try await then(made.file, made.film)
            } catch {
                // Given up by hand: another one may be on its way already.
                if Task.isCancelled { return }
                problem = error is Refused ? String(localized: "Pozwól Trendy dodawać zdjęcia w Ustawieniach iPhone’a.")
                    : String(localized: "Sprawdź internet i spróbuj jeszcze raz.")
            }
            if !Task.isCancelled { state = nil }
        }
    }

    /// The pages that cover the whole screen, one over another: only the uppermost says how far it is.
    @Published private var pages: [UUID] = []
    func opened(_ page: UUID) { if !pages.contains(page) { pages.append(page) } }
    func closed(_ page: UUID) { pages.removeAll { $0 == page } }
    func isUpper(_ page: UUID) -> Bool { pages.last == page }

    #if DEBUG
    func pose(_ state: State) { self.state = state }
    #endif
}

private struct PhoneSaverCover: ViewModifier {
    @ObservedObject private var saver = PhoneSaver.shared
    @State private var page = UUID()

    func body(content: Content) -> some View {
        content
            .overlay {
                if let state = saver.state, saver.isUpper(page) {
                    ZStack {
                        Color.black.opacity(0.45).ignoresSafeArea()
                        VStack(spacing: 14) {
                            switch state {
                            case .working(let part):
                                ZStack {
                                    Circle().stroke(.white.opacity(0.2), lineWidth: 5)
                                    Circle().trim(from: 0, to: part).stroke(Color.brand, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                    Text(part, format: .percent.precision(.fractionLength(0))).font(.display(17)).monospacedDigit()
                                }
                                .frame(width: 84, height: 84)
                                .animation(.linear(duration: 0.2), value: part)
                                Text("Przygotowuję plik").font(.subheadline.weight(.semibold))
                                Button { saver.cancel() } label: {
                                    Text("Anuluj").font(.footnote.weight(.semibold)).padding(.horizontal, 18).frame(height: 36)
                                        .background(.white.opacity(0.16), in: Capsule()).frame(height: 44).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            case .saved:
                                Image(systemName: "checkmark").font(.system(size: 34, weight: .bold)).foregroundStyle(Color.brand).frame(height: 60)
                                Text("Zapisano w Zdjęciach").font(.subheadline.weight(.semibold))
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 30).padding(.top, 24).padding(.bottom, state == .saved ? 26 : 14)
                        .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .glassPanel(radius: 28)
                        .environment(\.colorScheme, .dark)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: saver.busy)
            .sensoryFeedback(.success, trigger: saver.state == .saved) { _, now in now }
            .notice("Nie udało się zapisać na telefonie", Binding(get: { saver.isUpper(page) ? saver.problem : nil }, set: { saver.problem = $0 }))
            .onAppear { saver.opened(page) }
            .onDisappear { saver.closed(page) }
    }
}

extension View {
    /// For every page that covers the whole screen: how far the copy for the phone is.
    func savesToPhone() -> some View { modifier(PhoneSaverCover()) }
}
