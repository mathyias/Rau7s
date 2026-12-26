import AVFoundation
import CoreImage
import SwiftUI
import Vision

/// Finds the person in a picture, on the phone alone. Nothing of it is kept or sent anywhere.
final class PersonFinder: @unchecked Sendable {
    // The request remembers the picture before, which keeps the outline calm from one frame to the next.
    private let people = VNGeneratePersonSegmentationRequest()
    private let faces = VNDetectFaceRectanglesRequest()
    private let lock = NSLock()
    private lazy var context = CIContext(options: [.cacheIntermediates: false])

    init(_ quality: VNGeneratePersonSegmentationRequest.QualityLevel) {
        people.qualityLevel = quality
        people.outputPixelFormat = kCVPixelFormatType_OneComponent8
    }

    /// White where somebody is, as large as the picture, with a calm soft edge.
    func mask(_ image: CIImage) -> CIImage? {
        lock.lock()
        defer { lock.unlock() }
        // The finest outline is worth all there is to see; for the others half of it is enough.
        let part = people.qualityLevel == .accurate ? 1 : 0.5
        let seen = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
            .transformed(by: CGAffineTransform(scaleX: part, y: part))
        guard (try? VNImageRequestHandler(ciImage: seen).perform([people])) != nil,
              let found = people.results?.first?.pixelBuffer else { return nil }
        return Self.matte(found, size: image.extent.size, soft: people.qualityLevel == .accurate ? 0.0018 : 0.003, grow: 0.12)
            .transformed(by: CGAffineTransform(translationX: image.extent.minX, y: image.extent.minY))
    }

    /// What Vision gives has steps along the edge and is half clear in places, so that the words shine through the person.
    /// Softened first and made firm again, the edge becomes a smooth line and the person solid. `soft` is a part of the
    /// width, `grow` how far the person reaches over the edge.
    private static func matte(_ mask: CVPixelBuffer, size: CGSize, soft: CGFloat, grow: CGFloat) -> CIImage {
        // The values are shares, not colours: they must not go through a colour space.
        let raw = CIImage(cvPixelBuffer: mask, options: [.colorSpace: NSNull()])
        let firm: CGFloat = 2.6, shift = 0.5 - firm / 2 + grow * firm
        let red = CIVector(x: firm, y: 0, z: 0, w: 0)
        return raw.transformed(by: CGAffineTransform(scaleX: size.width / raw.extent.width, y: size.height / raw.extent.height))
            .clampedToExtent()
            .applyingGaussianBlur(sigma: size.width * soft)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": red, "inputGVector": red, "inputBVector": red, "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: shift, y: shift, z: shift, w: 0),
            ])
            .applyingFilter("CIColorClamp")
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    /// Where the person is and, when asked for, the picture everything but them can be seen through.
    func look(_ handler: VNImageRequestHandler, cutout: Bool) -> (grid: PersonGrid, cut: CGImage?)? {
        lock.lock()
        defer { lock.unlock() }
        guard (try? handler.perform(cutout ? [people] : [people, faces])) != nil,
              let mask = people.results?.first?.pixelBuffer else { return nil }
        if cutout { return (PersonGrid(), cut(mask)) }
        var grid = PersonGrid()
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask), row = CVPixelBufferGetBytesPerRow(mask)
        guard width >= PersonGrid.columns, height >= PersonGrid.rows else { return nil }
        var counts = [Float](repeating: 0, count: grid.body.count)
        for y in stride(from: 0, to: height, by: 2) {
            for x in stride(from: 0, to: width, by: 2) {
                let index = y * PersonGrid.rows / height * PersonGrid.columns + x * PersonGrid.columns / width
                grid.body[index] += Float(base[y * row + x]) / 255
                counts[index] += 1
            }
        }
        for index in counts.indices where counts[index] > 0 { grid.body[index] /= counts[index] }
        for face in faces.results ?? [] {
            // Vision counts from the bottom.
            let box = CGRect(x: face.boundingBox.minX, y: 1 - face.boundingBox.maxY, width: face.boundingBox.width, height: face.boundingBox.height)
            for y in 0..<PersonGrid.rows {
                for x in 0..<PersonGrid.columns
                where box.contains(CGPoint(x: (Double(x) + 0.5) / Double(PersonGrid.columns), y: (Double(y) + 0.5) / Double(PersonGrid.rows))) {
                    grid.face[y * PersonGrid.columns + x] = 1
                }
            }
        }
        return (grid, nil)
    }

    /// Solid where nobody is. The camera is always a moment ahead of it, so the person reaches a little further here.
    private func cut(_ mask: CVPixelBuffer) -> CGImage? {
        let size = CGSize(width: 432, height: 540)
        let empty = Self.matte(mask, size: size, soft: 0.004, grow: 0.2)
            .applyingFilter("CIColorInvert").applyingFilter("CIMaskToAlpha")
        return context.createCGImage(empty, from: CGRect(origin: .zero, size: size))
    }

    /// Where the person is during a finished film, looked at twice a second, or in a photo.
    static func looks(_ shot: CapturedShot) async -> [(time: Double, grid: PersonGrid)] {
        let photo = shot.photo, film = shot.film
        return await Task.detached(priority: .userInitiated) { () async -> [(time: Double, grid: PersonGrid)] in
            let finder = PersonFinder(.fast)
            guard let film else {
                return finder.look(VNImageRequestHandler(cgImage: photo), cutout: false).map { [(time: 0.0, grid: $0.grid)] } ?? []
            }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: film.url))
            generator.maximumSize = CGSize(width: 432, height: 540)
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
            var result: [(time: Double, grid: PersonGrid)] = []
            for time in stride(from: 0, to: max(0.4, film.length), by: 0.5) {
                if Task.isCancelled { break }
                guard let picture = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image,
                      let seen = finder.look(VNImageRequestHandler(cgImage: picture), cutout: false) else { continue }
                result.append((time, seen.grid))
            }
            return result
        }.value
    }
}

/// What the camera knows about the person in front of it, for the words that go round or behind them.
@MainActor
final class WordRoom: ObservableObject {
    /// Solid where nobody is.
    @Published private(set) var cut: CGImage?
    private var grid = PersonGrid()
    private var kept: (line: String, spot: WordSpot)?

    func see(_ grid: PersonGrid, _ cut: CGImage?) {
        self.grid = grid.following(self.grid)
        if cut != nil || self.cut != nil { self.cut = cut }
    }

    func forget() {
        grid = PersonGrid()
        cut = nil
        kept = nil
    }

    /// A line being sung stays where it began, or nobody could read it. Before the film it follows the person.
    func spot(_ line: SongLine, _ music: PostMusic, sung: Bool) -> WordSpot {
        let key = "\(line.at) \(sung) \(music.style)"
        if sung, let kept, kept.line == key { return kept.spot }
        let spot = WordPlacer.place(line.text, music.style, in: grid, home: (music.x, music.y), last: kept?.spot,
                                     // Before the film the buttons lie at the top of the picture.
                                     top: sung ? 0.1 : 0.3)
        kept = (key, spot)
        return spot
    }

    #if DEBUG
    /// The simulator has no camera and nobody in front of it: a stand-in for the pictures of tools/screens.sh.
    func pose() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 192, height: 240))
        cut = renderer.image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 192, height: 240))
            context.cgContext.setBlendMode(.clear)
            context.cgContext.fillEllipse(in: CGRect(x: 68, y: 60, width: 56, height: 72))
            context.cgContext.fillEllipse(in: CGRect(x: 36, y: 126, width: 120, height: 200))
        }.cgImage
        for row in 0..<PersonGrid.rows {
            for column in 0..<PersonGrid.columns {
                let index = row * PersonGrid.columns + column
                if (4...7).contains(column), (4...8).contains(row) { grid.body[index] = 1; grid.face[index] = 1 }
                if (3...8).contains(column), row > 8 { grid.body[index] = 1 }
            }
        }
    }
    #endif
}

/// The words of a song behind the person of a film. They become a part of the film, since only there it is known who
/// stands before them.
struct WordsBehind: @unchecked Sendable {
    private struct Line {
        let from: Double
        let picture: CIImage?
        let spot: WordSpot
    }
    private let lines: [Line]
    private let span: Double
    private static let density = 0.75
    private let finder: PersonFinder

    /// The published film gets the finest outline, which takes longer than the film lasts. While it is worked on a quicker
    /// one has to do.
    @MainActor init?(_ music: PostMusic, finest: Bool = false) {
        finder = PersonFinder(finest ? .accurate : .balanced)
        span = music.span
        lines = music.lines.map { line in
            let spot = WordPlacer.behind(line.text, music.style, x: music.x, y: music.y)
            var picture: CIImage?
            if !line.text.isEmpty {
                // As large as the film is wide: 1080.
                let renderer = ImageRenderer(content: WordLook(line: line, style: music.style.behind, size: 25 / 340 * 1080 * spot.scale,
                                                                 width: 1080 * spot.width)
                    .frame(width: 1080 * spot.width).padding(16).environment(\.dynamicTypeSize, .large))
                // There can be forty of them: a little smaller than the film, which nobody sees behind somebody who moves.
                renderer.scale = Self.density
                picture = renderer.cgImage.map { CIImage(cgImage: $0) }
            }
            return Line(from: max(0, line.at - music.start), picture: picture, spot: spot)
        }
        guard lines.contains(where: { $0.picture != nil }) else { return nil }
    }

    /// `source` is the frame as it was taken, `image` the same with its look.
    func apply(to image: CIImage, source: CIImage, at time: Double) -> CIImage {
        let now = time.truncatingRemainder(dividingBy: max(1, span)) + 0.05
        guard let line = lines.last(where: { $0.from <= now }), let picture = line.picture else { return image }
        let frame = image.extent
        // They come up quickly, as in the app.
        let grown = min(1, 0.82 + (now - line.from) * 1.6)
        let scale = frame.width / 1080 / Self.density * grown
        let words = picture.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let placed = words.transformed(by: CGAffineTransform(
            translationX: frame.minX + frame.width * line.spot.x - words.extent.width / 2,
            y: frame.minY + frame.height * (1 - line.spot.y) - words.extent.height / 2))
        let covered = placed.composited(over: image).cropped(to: frame)
        guard let mask = finder.mask(source) else { return covered }
        return image.applyingFilter("CIBlendWithRedMask", parameters: [kCIInputBackgroundImageKey: covered, kCIInputMaskImageKey: mask])
            .cropped(to: frame)
    }
}
