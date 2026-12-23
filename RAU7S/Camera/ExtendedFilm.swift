import AVFoundation
import CoreImage

/// A film the way friends may see it: the raw seconds before it, the film, and the raw seconds after it, in one piece.
/// Nothing new is stored for it. The three are put together on the phone, from the film and from the recording that holds
/// what was before and after it.
@MainActor
final class ExtendedFilm {
    let item: AVPlayerItem
    /// How long the three parts are, in seconds.
    let before: Double
    let film: Double
    let after: Double
    /// The tracks do not keep their files alive.
    private let assets: [AVURLAsset]

    /// Both are files on the phone. In the studio the film has no filter and nothing drawn on it yet, so they are given here.
    init(moment: URL, film url: URL, adjustments: PhotoAdjustments = PhotoAdjustments(), overlay: CGImage? = nil) async throws {
        let around = AVURLAsset(url: moment), middle = AVURLAsset(url: url)
        guard let raw = try await around.loadTracks(withMediaType: .video).first,
              let picture = try await middle.loadTracks(withMediaType: .video).first else { throw LibraryError.incomplete }
        let whole = try await raw.load(.timeRange), taken = try await picture.load(.timeRange)
        let split = CMTime(seconds: MomentSpan.split(of: whole.duration.seconds, film: true), preferredTimescale: 600)
        let mix = AVMutableComposition()
        guard let video = mix.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw LibraryError.incomplete
        }
        var steps: [MomentStep] = []
        func add(_ range: CMTimeRange, of track: AVAssetTrack, finish: FilmFinish? = nil) throws {
            guard range.duration.seconds > 0.02 else { return }
            let start = steps.last?.timeRange.end ?? .zero
            try video.insertTimeRange(range, of: track, at: start)
            steps.append(MomentStep(range: CMTimeRange(start: start, duration: range.duration), track: video.trackID, finish: finish))
        }
        try add(CMTimeRange(start: whole.start, duration: split), of: raw)
        let start = steps.last?.timeRange.end ?? .zero
        try add(taken, of: picture, finish: FilmFinish(adjustments: adjustments, overlay: overlay.map { CIImage(cgImage: $0) }))
        // Only the film itself was ever recorded with sound.
        if let sound = try await middle.loadTracks(withMediaType: .audio).first {
            let heard = try await sound.load(.timeRange).intersection(taken)
            if heard.duration.seconds > 0 {
                try mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
                    .insertTimeRange(heard, of: sound, at: start + (heard.start - taken.start))
            }
        }
        try add(CMTimeRange(start: whole.start + split, end: whole.end), of: raw)

        let drawing = AVMutableVideoComposition()
        drawing.customVideoCompositorClass = MomentCompositor.self
        drawing.renderSize = CGSize(width: VideoFormat.film.width, height: VideoFormat.film.height)
        drawing.frameDuration = CMTime(value: 1, timescale: 30)
        drawing.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        drawing.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        drawing.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        drawing.instructions = steps
        let item = AVPlayerItem(asset: mix)
        item.videoComposition = drawing
        self.item = item
        before = split.seconds
        film = taken.duration.seconds
        after = max(0, whole.duration.seconds - split.seconds)
        assets = [around, middle]
    }
}

/// What the studio does to a film: the filter, and over it what was drawn and stuck on.
struct FilmFinish: @unchecked Sendable {
    let adjustments: PhotoAdjustments
    let overlay: CIImage?
}

/// One part of the whole, for the compositor.
private final class MomentStep: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let track: CMPersistentTrackID
    let finish: FilmFinish?

    init(range: CMTimeRange, track: CMPersistentTrackID, finish: FilmFinish?) {
        timeRange = range
        self.track = track
        self.finish = finish
        requiredSourceTrackIDs = [NSNumber(value: track)]
    }
}

/// Draws every frame in one size: the recording is smaller than the film, and the film must not jump where they meet.
private final class MomentCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let context = CIContext(options: [.cacheIntermediates: false])

    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
    }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        autoreleasepool {
            guard let step = request.videoCompositionInstruction as? MomentStep,
                  let source = request.sourceFrame(byTrackID: step.track),
                  let target = request.renderContext.newPixelBuffer() else {
                request.finish(with: LibraryError.incomplete)
                return
            }
            var image = CIImage(cvPixelBuffer: source)
            if let finish = step.finish {
                let time = (request.compositionTime - step.timeRange.start).seconds
                image = finish.adjustments.apply(to: image, frame: Int((time * 30).rounded()))
                if let overlay = finish.overlay { image = fitted(overlay, to: image.extent).composited(over: image) }
            }
            let frame = CGRect(origin: .zero, size: request.renderContext.size)
            context.render(fitted(image, to: frame), to: target, bounds: frame, colorSpace: CGColorSpace(name: CGColorSpace.itur_709))
            request.finish(withComposedVideoFrame: target)
        }
    }

    private func fitted(_ image: CIImage, to frame: CGRect) -> CIImage {
        let extent = image.extent
        guard extent.size != frame.size, extent.width > 0, extent.height > 0 else { return image }
        return image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY)
            .concatenating(CGAffineTransform(scaleX: frame.width / extent.width, y: frame.height / extent.height)))
    }
}
