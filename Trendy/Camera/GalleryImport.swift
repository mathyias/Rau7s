import AVFoundation
import CoreImage
import ImageIO
import PhotosUI
import SwiftUI

/// A photo or a film chosen from the gallery, before its frame is set.
enum GalleryPick {
    case photo(CGImage)
    case film(GalleryFilm)

    func discard() {
        if case .film(let film) = self { try? FileManager.default.removeItem(at: film.url) }
    }
}

struct GalleryFilm {
    /// A copy of our own: the gallery takes its file back as soon as it has been handed over.
    let url: URL
    let length: Double
    /// As it is watched, upright.
    let size: CGSize
}

struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let ending = received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("gallery-\(UUID().uuidString).\(ending.isEmpty ? "mov" : ending)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

struct GalleryError: LocalizedError {
    let errorDescription: String?
    static var unreadable: GalleryError { GalleryError(errorDescription: String(localized: "Nie udało się wczytać tego pliku z galerii.")) }
    static var short: GalleryError {
        GalleryError(errorDescription: String(localized: "Ten film jest za krótki. Wybierz taki, który trwa co najmniej sekundę."))
    }
}

enum GalleryImport {
    static func load(_ item: PhotosPickerItem) async throws -> GalleryPick {
        // A Live Photo counts as a photo.
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .image) }) {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = await Task.detached(operation: { photo(from: data) }).value else { throw GalleryError.unreadable }
            return .photo(image)
        }
        guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw GalleryError.unreadable }
        return try await film(movie.url)
    }

    static func film(_ url: URL) async throws -> GalleryPick {
        do {
            let asset = AVURLAsset(url: url)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw GalleryError.unreadable }
            let length = try await asset.load(.duration).seconds
            guard length >= FilmLimits.shortest else { throw GalleryError.short }
            let (natural, turn) = try await track.load(.naturalSize, .preferredTransform)
            let shown = CGRect(origin: .zero, size: natural).applying(turn)
            guard shown.width > 0, shown.height > 0 else { throw GalleryError.unreadable }
            return .film(GalleryFilm(url: url, length: length, size: shown.size))
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// Upright and never larger than a photo needs to be.
    static func photo(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 3600]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// `crop` says which part stays: 0 to 1 of the width and of the height, from the top left corner.
    static func cut(_ image: CGImage, to crop: CGRect) -> CGImage? {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let part = CGRect(x: crop.minX * width, y: crop.minY * height, width: crop.width * width, height: crop.height * height)
        // Four to five to the pixel, like a photo of the camera.
        let unit = floor(min(part.width / 4, part.height / 5, 432))
        guard unit > 0, let context = CGContext(data: nil, width: Int(unit) * 4, height: Int(unit) * 5, bitsPerComponent: 8,
                                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let piece = image.cropping(to: part) else { return nil }
        // A picture with see-through parts lies on black.
        let whole = CGRect(x: 0, y: 0, width: unit * 4, height: unit * 5)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(whole)
        context.interpolationQuality = .high
        context.draw(piece, in: whole)
        return context.makeImage()
    }

    /// Fifteen seconds at most from `start`, four to five, in the same form in which the camera gives its films.
    static func cut(_ film: GalleryFilm, from start: Double, to crop: CGRect) async throws -> CapturedShot {
        let source = AVURLAsset(url: film.url)
        guard let picture = try await source.loadTracks(withMediaType: .video).first else { throw GalleryError.unreadable }
        let (range, turn) = try await picture.load(.timeRange, .preferredTransform)
        // A breath under the limit: the sound can end a little after the last picture.
        let asked = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                duration: CMTime(seconds: FilmLimits.longest - 0.1, preferredTimescale: 600))
        let span = range.intersection(asked)
        guard span.duration.seconds > 0.5 else { throw GalleryError.short }
        let mix = AVMutableComposition()
        guard let pictures = mix.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw GalleryError.unreadable
        }
        try pictures.insertTimeRange(span, of: picture, at: .zero)
        pictures.preferredTransform = turn
        var heard = false
        if let sound = try await source.loadTracks(withMediaType: .audio).first {
            let part = try await sound.load(.timeRange).intersection(span)
            if part.duration.seconds > 0.05, let track = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try track.insertTimeRange(part, of: sound, at: part.start - span.start)
                heard = true
            }
        }

        let size = CGSize(width: VideoFormat.master.width, height: VideoFormat.master.height)
        let looks = try await AVMutableVideoComposition.videoComposition(with: mix, applyingCIFiltersWithHandler: { request in
            let whole = request.sourceImage.extent
            let part = CGRect(x: whole.minX + crop.minX * whole.width, y: whole.minY + (1 - crop.maxY) * whole.height,
                              width: crop.width * whole.width, height: crop.height * whole.height)
            let image = request.sourceImage.clampedToExtent()
                .transformed(by: CGAffineTransform(translationX: -part.minX, y: -part.minY))
                .transformed(by: CGAffineTransform(scaleX: size.width / part.width, y: size.height / part.height))
                .cropped(to: CGRect(origin: .zero, size: size))
            request.finish(with: image, context: nil)
        })
        looks.renderSize = size
        looks.frameDuration = CMTime(value: 1, timescale: 30)
        // A film in HDR comes out in the ordinary colours that every screen shows alike.
        looks.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        looks.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        looks.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2

        guard let export = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetHighestQuality) else {
            throw GalleryError.unreadable
        }
        let url = FilmFile.newURL()
        export.outputURL = url
        export.outputFileType = .mp4
        export.videoComposition = looks
        await withTaskCancellationHandler { await export.export() } onCancel: { export.cancelExport() }
        withExtendedLifetime(source) {}
        do {
            try Task.checkCancellation()
            guard export.status == .completed else { throw export.error ?? GalleryError.unreadable }
            let made = AVURLAsset(url: url)
            let length = try await made.load(.duration).seconds
            let generator = AVAssetImageGenerator(asset: made)
            generator.appliesPreferredTrackTransform = true
            let poster = try await generator.image(at: .zero).image
            return CapturedShot(photo: poster, film: FilmFile(url: url, length: length, sound: heard), imported: true)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}

/// Which part of the picture goes into the post, and for a long film also which fifteen seconds of it.
@MainActor
struct GalleryFrame: View {
    let pick: GalleryPick
    let cancel: () -> Void
    let done: (CapturedShot) -> Void

    @State private var zoom: CGFloat = 1
    @State private var zoomBase: CGFloat = 1
    /// How far the picture is moved, in widths of the frame, so that it stays in place when the phone is unfolded.
    @State private var shift = CGSize.zero
    @State private var shiftBase = CGSize.zero
    @State private var start = 0.0
    @State private var working: Task<Void, Never>?
    @State private var error: String?
    private static let maxZoom: CGFloat = 5

    private var size: CGSize {
        switch pick {
        case .photo(let image): CGSize(width: image.width, height: image.height)
        case .film(let film): film.size
        }
    }

    /// The picture in widths of the frame, which itself is 1 by 1.25.
    private func shown(_ zoom: CGFloat) -> CGSize {
        let scale = max(1 / size.width, 1.25 / size.height) * zoom
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    private func clamped(_ value: CGSize, _ zoom: CGFloat) -> CGSize {
        let room = shown(zoom)
        let x = max(0, (room.width - 1) / 2), y = max(0, (room.height - 1.25) / 2)
        return CGSize(width: min(x, max(-x, value.width)), height: min(y, max(-y, value.height)))
    }

    private var crop: CGRect {
        let room = shown(zoom)
        return CGRect(x: ((room.width - 1) / 2 - shift.width) / room.width,
                      y: ((room.height - 1.25) / 2 - shift.height) / room.height,
                      width: 1 / room.width, height: 1.25 / room.height)
    }

    var body: some View {
        Stage { plan, _ in
            picture(plan.picture.width).placed(plan.picture)
            if plan.wide {
                VStack(alignment: .leading, spacing: 14) {
                    title
                    hints
                    Spacer(minLength: 0)
                    StageButton(title: "Dalej", busy: working != nil, action: finish)
                }
                .padding(.horizontal, 16).padding(.vertical, 18)
                .placed(plan.panel)
            } else {
                if plan.over { StageShade() }
                title.padding(.horizontal, 14).placed(plan.header, alignment: .leading)
                if plan.over, !long {
                    StageNote(text: Text("Przeciągnij i powiększ, by ustawić kadr."), symbol: "arrow.up.and.down.and.arrow.left.and.right")
                        .offset(y: plan.header.maxY)
                }
                VStack(spacing: 10) {
                    // On the picture the choice of the part has its own glass.
                    if plan.over { if long { hints.padding(12).liquidGlass(RoundedRectangle(cornerRadius: 22, style: .continuous)) } }
                    else {
                        hints
                        Spacer(minLength: 0)
                    }
                    StageButton(title: "Dalej", busy: working != nil, action: finish)
                }
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, plan.over ? 27 : 18)
                .placed(plan.over ? CGRect(x: 0, y: plan.screen.height - 220, width: plan.panel.width, height: 220) : plan.panel, alignment: .bottom)
            }
        } buttons: { _ in
            Button {
                working?.cancel()
                cancel()
            } label: { StageIcon(symbol: "xmark") }
            .accessibilityLabel("Anuluj")
        }
        .notice("Nie udało się wczytać z galerii", $error)
        #if DEBUG
        .task {
            // For the pictures: a film goes through the cut by itself.
            guard ScreenTour.screen == "camera-film-cut" else { return }
            zoom = 1.5; zoomBase = 1.5
            shift = clamped(CGSize(width: 1, height: 1), zoom); shiftBase = shift
            finish()
        }
        #endif
    }

    private var title: some View {
        Text("Ustaw kadr").font(.heading(17)).lineLimit(1).frame(minHeight: StagePlan.line).accessibilityAddTraits(.isHeader)
    }

    private var long: Bool {
        if case .film(let film) = pick { return film.length > FilmLimits.longest }
        return false
    }

    private func picture(_ width: CGFloat) -> some View {
        let room = shown(zoom)
        return Color.black
            .overlay {
                Group {
                    switch pick {
                    case .photo(let image): Image(decorative: image, scale: 1).resizable()
                    case .film(let film): ClipView(url: film.url, start: start, length: FilmLimits.longest, paused: working != nil)
                    }
                }
                .frame(width: room.width * width, height: room.height * width)
                .offset(x: shift.width * width, y: shift.height * width)
            }
            .frame(width: width, height: width * 1.25)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged {
                        shift = clamped(CGSize(width: shiftBase.width + $0.translation.width / width,
                                               height: shiftBase.height + $0.translation.height / width), zoom)
                    }
                    .onEnded { _ in shiftBase = shift }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged {
                        zoom = min(Self.maxZoom, max(1, zoomBase * $0.magnification))
                        shift = clamped(shift, zoom)
                    }
                    .onEnded { _ in zoomBase = zoom; shiftBase = shift }
            )
            .allowsHitTesting(working == nil)
            .accessibilityLabel("Podgląd kadru")
            .accessibilityAdjustableAction { direction in
                zoom = min(Self.maxZoom, max(1, zoom + (direction == .increment ? 0.25 : -0.25)))
                zoomBase = zoom
                shift = clamped(shift, zoom); shiftBase = shift
            }
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 10) {
            if case .film(let film) = pick, film.length > FilmLimits.longest {
                HStack {
                    Text("Fragment filmu").font(.footnote.weight(.semibold))
                    Spacer(minLength: 8)
                    Text(verbatim: "\(clock(start)) – \(clock(start + FilmLimits.longest))")
                        .font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                }
                Slider(value: $start, in: 0...(film.length - FilmLimits.longest))
                    .tint(Color.brand)
                    .accessibilityLabel("Fragment filmu")
            }
            // The choice of the part takes its place: below the folded picture there is room for one of them.
            if !long {
                Text("Przeciągnij i powiększ, by ustawić kadr.")
                    .font(.footnote).foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .disabled(working != nil)
    }

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded()).formatted(.time(pattern: .minuteSecond))
    }

    private func finish() {
        guard working == nil else { return }
        let crop = crop, start = start, pick = pick
        working = Task {
            do {
                let shot: CapturedShot
                switch pick {
                case .photo(let image):
                    guard let part = await Task.detached(operation: { GalleryImport.cut(image, to: crop) }).value else {
                        throw GalleryError.unreadable
                    }
                    shot = CapturedShot(photo: part, imported: true)
                case .film(let film):
                    shot = try await GalleryImport.cut(film, from: start, to: crop)
                }
                if Task.isCancelled { shot.film?.discard(); return }
                done(shot)
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            working = nil
        }
    }
}

/// The chosen part of a film, over and over and without its sound.
private struct ClipView: UIViewRepresentable {
    let url: URL
    let start: Double
    let length: Double
    let paused: Bool

    func makeUIView(context: Context) -> ClipPlayerView { ClipPlayerView(url: url, length: length) }

    func updateUIView(_ view: ClipPlayerView, context: Context) { view.show(from: start, paused: paused) }

    static func dismantleUIView(_ view: ClipPlayerView, coordinator: ()) { view.stop() }
}

private final class ClipPlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private let player: AVPlayer
    private let length: Double
    private var start = 0.0
    private var paused = false
    private var watch: Any?
    private var ended: NSObjectProtocol?

    init(url: URL, length: Double) {
        player = AVPlayer(url: url)
        self.length = length
        super.init(frame: .zero)
        player.isMuted = true
        player.actionAtItemEnd = .none
        let layer = self.layer as! AVPlayerLayer
        layer.player = player
        // The view has the shape of the film already.
        layer.videoGravity = .resize
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, time.seconds > self.start + self.length else { return }
                self.rewind()
            }
        }
        ended = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem,
                                                       queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rewind() }
        }
        player.play()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(from start: Double, paused: Bool) {
        if start != self.start {
            self.start = start
            rewind()
        }
        guard paused != self.paused else { return }
        self.paused = paused
        if paused { player.pause() } else { player.play() }
    }

    private func rewind() {
        player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero,
                    toleranceAfter: CMTime(value: 1, timescale: 10))
    }

    func stop() {
        player.pause()
        if let watch { player.removeTimeObserver(watch) }
        if let ended { NotificationCenter.default.removeObserver(ended) }
        watch = nil
        ended = nil
    }
}
