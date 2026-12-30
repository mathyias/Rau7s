import AVFoundation
import CoreImage
import UIKit

/// The size and weight of what the camera writes.
struct VideoFormat {
    let width: Int
    let height: Int
    let bitRate: Int
    var codec = AVVideoCodecType.h264

    /// A film as the camera takes it, rich enough to be worked on.
    static let master = VideoFormat(width: 1080, height: 1350, bitRate: 10_000_000)
    /// A film as it is published: fifteen seconds take about four megabytes. HEVC looks the same at half the weight, and
    /// every phone that runs the app plays it.
    static let film = VideoFormat(width: 1080, height: 1350, bitRate: 2_300_000, codec: .hevc)
    /// Where there is no HEVC to write.
    static let plainFilm = VideoFormat(width: 1080, height: 1350, bitRate: 4_000_000)

    var settings: [String: Any] {
        var compression: [String: Any] = [AVVideoAverageBitRateKey: bitRate]
        if codec == .h264 { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        return [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression,
        ]
    }
}

/// Fresh pixel buffers of one size, and pictures drawn into them. Used from one queue or task at a time.
final class FramePool {
    private let format: VideoFormat
    private let pool: CVPixelBufferPool?

    init(_ format: VideoFormat) {
        self.format = format
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: format.width,
            kCVPixelBufferHeightKey as String: format.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        var made: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &made)
        pool = made
    }

    /// The part `crop` of the picture, over the whole buffer.
    func draw(_ image: CIImage, crop: CGRect, with context: CIContext) -> CVPixelBuffer? {
        guard let pool, crop.width > 0, crop.height > 0 else { return nil }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let copy = made else { return nil }
        CVBufferSetAttachment(copy, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(copy, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(copy, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        let size = CGSize(width: format.width, height: format.height)
        let scaled = image.cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: size.width / crop.width, y: size.height / crop.height))
        context.render(scaled, to: copy, bounds: CGRect(origin: .zero, size: size),
                       colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
        return copy
    }
}

/// A film that has just been taken: a file on the phone that nobody else has seen yet.
struct FilmFile: Equatable, Sendable {
    let url: URL
    let length: Double
    let sound: Bool

    static func newURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("film-\(UUID().uuidString).mp4")
    }

    func discard() { try? FileManager.default.removeItem(at: url) }
}

/// Writes a film while it is being taken. All of it happens on the queue of the camera.
final class FilmWriter {
    let url = FilmFile.newURL()
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var audio: AVAssetWriterInput?
    private(set) var heard = false
    private var began = false

    /// Ready to take the first frame at once: starting the encoder takes a moment, so it is done before the button is pressed.
    init(sound: Bool) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: VideoFormat.master.settings)
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        guard writer.canAdd(video) else { throw LibraryError.incomplete }
        writer.add(video)
        if sound {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000,
            ])
            input.expectsMediaDataInRealTime = true
            if writer.canAdd(input) {
                writer.add(input)
                audio = input
            }
        }
        guard writer.startWriting() else { throw writer.error ?? LibraryError.incomplete }
    }

    func begin(at time: Double) {
        writer.startSession(atSourceTime: Self.stamp(time))
        began = true
    }

    /// False once the film cannot be written any more. A frame the encoder has no room for is only left out.
    func append(_ frame: CVPixelBuffer, at time: Double) -> Bool {
        guard began, writer.status == .writing else { return false }
        return !video.isReadyForMoreMediaData || adaptor.append(frame, withPresentationTime: Self.stamp(time))
    }

    func append(sound: CMSampleBuffer) {
        guard began, writer.status == .writing, let audio, audio.isReadyForMoreMediaData else { return }
        if audio.append(sound) { heard = true }
    }

    func finish(at time: Double, _ done: @escaping @Sendable (Bool) -> Void) {
        guard writer.status == .writing else { done(false); return }
        writer.endSession(atSourceTime: Self.stamp(time))
        video.markAsFinished()
        audio?.markAsFinished()
        let writer = self.writer
        writer.finishWriting { done(writer.status == .completed) }
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: url)
    }

    private static func stamp(_ time: Double) -> CMTime { CMTime(seconds: time, preferredTimescale: 90_000) }
}

/// Everything that turns the film from the camera into the one that is published.
struct FilmRecipe: Sendable {
    let film: FilmFile
    let adjustments: PhotoAdjustments
    /// What was drawn and stuck on: the same picture over every frame.
    let overlay: CGImage?
    /// False leaves the sound out of the file altogether, so nobody can find it there.
    let keepsSound: Bool
    /// The words of the song behind the person.
    var words: WordsBehind?
    /// The stickers that move, over everything else.
    var sprites: [MovingSprite] = []
    /// Worked into the frames before anything else.
    var effect: EffectStage?
    /// Rich enough to be worked on again.
    var master = false
    /// The words of the song over the picture, for a copy that leaves the app; in the app they are drawn there.
    var sung: SongFrames?
    /// Whose it is, in the lower corner; made for a picture 1080 wide.
    var mark: CGImage?
}

struct RenderedFilm: Sendable {
    let data: Data
    let length: Double
    let sound: Bool
}

enum FilmRenderer {
    /// The system takes the picture engine away from an app in the background, and the frames made then can come out black.
    /// A film that was being made at such a time is made again when the app is back.
    static func render(_ recipe: FilmRecipe, progress: @escaping @Sendable (Double) -> Void) async throws -> RenderedFilm {
        let presence = await AppPresence.shared
        for _ in 0..<4 {
            while await presence.away { try await Task.sleep(for: .milliseconds(300)) }
            let before = await presence.leaves
            do {
                let film = try await make(recipe, progress: progress)
                if await presence.leaves == before { return film }
            } catch {
                if await presence.leaves == before || error is CancellationError { throw error }
            }
        }
        throw LibraryError.incomplete
    }

    private static func make(_ recipe: FilmRecipe, progress: @escaping @Sendable (Double) -> Void) async throws -> RenderedFilm {
        let work = Task.detached(priority: .userInitiated) { try await write(recipe, progress: progress) }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    private static func write(_ recipe: FilmRecipe, progress: @Sendable (Double) -> Void) async throws -> RenderedFilm {
        let asset = AVURLAsset(url: recipe.film.url)
        guard let picture = try await asset.loadTracks(withMediaType: .video).first else { throw LibraryError.incomplete }
        let length = try await asset.load(.duration).seconds
        let reader = try AVAssetReader(asset: asset)
        let frames = AVAssetReaderTrackOutput(track: picture, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        frames.alwaysCopiesSampleData = false
        guard reader.canAdd(frames) else { throw LibraryError.incomplete }
        reader.add(frames)

        let url = FilmFile.newURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // The index at the front: it starts to play before all of it has come.
        writer.shouldOptimizeForNetworkUse = true
        let light = recipe.master ? VideoFormat.master.settings : VideoFormat.film.settings
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: writer.canApply(outputSettings: light, forMediaType: .video)
            ? light : VideoFormat.plainFilm.settings)
        video.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        guard writer.canAdd(video) else { throw LibraryError.incomplete }
        writer.add(video)

        // The sound goes over as it is.
        var sound: (output: AVAssetReaderTrackOutput, input: AVAssetWriterInput)?
        if recipe.keepsSound, let track = try await asset.loadTracks(withMediaType: .audio).first,
           let format = try await track.load(.formatDescriptions).first {
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
            input.expectsMediaDataInRealTime = false
            if reader.canAdd(output), writer.canAdd(input) {
                reader.add(output)
                writer.add(input)
                sound = (output, input)
            }
        }

        guard reader.startReading() else { throw reader.error ?? LibraryError.incomplete }
        guard writer.startWriting() else { throw writer.error ?? LibraryError.incomplete }
        writer.startSession(atSourceTime: .zero)
        let context = CIContext(options: [.cacheIntermediates: false])
        let pool = FramePool(recipe.master ? .master : .film)
        let overlay = recipe.overlay.map { CIImage(cgImage: $0) }, mark = recipe.mark.map { CIImage(cgImage: $0) }
        var count = 0, watching = true, listening = sound != nil
        do {
            // Turn by turn: a writer that gets only pictures for a while stops asking for them until the sound catches up.
            while watching || listening {
                try Task.checkCancellation()
                guard writer.status == .writing else { throw writer.error ?? LibraryError.incomplete }
                var idle = true
                if watching, video.isReadyForMoreMediaData {
                    idle = false
                    if let sample = frames.copyNextSampleBuffer() {
                        let words = await recipe.sung?.picture(at: CMSampleBufferGetPresentationTimeStamp(sample).seconds)
                        try autoreleasepool {
                            guard let pixels = CMSampleBufferGetImageBuffer(sample) else { return }
                            let time = CMSampleBufferGetPresentationTimeStamp(sample)
                            let taken = CIImage(cvPixelBuffer: pixels)
                            let source = recipe.effect?.apply(to: taken, at: time.seconds) ?? taken
                            var image = recipe.adjustments.apply(to: source, frame: count)
                            if let behind = recipe.words { image = behind.apply(to: image, source: source, at: time.seconds) }
                            let extent = image.extent
                            if let overlay {
                                image = overlay.transformed(by: CGAffineTransform(scaleX: extent.width / overlay.extent.width,
                                                                                 y: extent.height / overlay.extent.height))
                                    .composited(over: image)
                            }
                            for sprite in recipe.sprites { image = sprite.lay(over: image, at: time.seconds) }
                            if let words {
                                image = words.transformed(by: CGAffineTransform(scaleX: extent.width / words.extent.width,
                                                                               y: extent.height / words.extent.height))
                                    .composited(over: image)
                            }
                            if let mark {
                                image = mark.transformed(by: CGAffineTransform(scaleX: extent.width / 1080, y: extent.width / 1080))
                                    .composited(over: image)
                            }
                            guard let frame = pool.draw(image, crop: extent, with: context),
                                  adaptor.append(frame, withPresentationTime: time) else {
                                throw writer.error ?? LibraryError.incomplete
                            }
                            count += 1
                            if count % 10 == 0 { progress(min(1, time.seconds / max(0.1, length))) }
                        }
                    } else {
                        video.markAsFinished()
                        watching = false
                    }
                }
                if listening, let sound, sound.input.isReadyForMoreMediaData {
                    idle = false
                    if let sample = sound.output.copyNextSampleBuffer() {
                        guard sound.input.append(sample) else { throw writer.error ?? LibraryError.incomplete }
                    } else {
                        sound.input.markAsFinished()
                        listening = false
                    }
                }
                if idle { try await Task.sleep(for: .milliseconds(4)) }
            }
            guard reader.status == .completed, count > 0 else { throw reader.error ?? LibraryError.incomplete }
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            throw error
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? LibraryError.incomplete }
        return RenderedFilm(data: try Data(contentsOf: url), length: length, sound: sound != nil)
    }
}

/// Whether the app is in the background, and how many times it has gone there.
@MainActor
final class AppPresence {
    static let shared = AppPresence()
    private(set) var away = UIApplication.shared.applicationState == .background
    private(set) var leaves = 0

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                AppPresence.shared.away = true
                AppPresence.shared.leaves += 1
            }
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppPresence.shared.away = false }
        }
    }
}
