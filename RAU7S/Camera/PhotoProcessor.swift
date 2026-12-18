import SwiftUI
import CoreImage

enum FilmLook: String, CaseIterable {
    case published = "Obecne"
    case original = "Oryginał"
    case chrome = "Chrom"
    case instant = "Retro"
    case noir = "Noir"

    fileprivate var filter: String? {
        switch self {
        case .published, .original: return nil
        case .chrome: return "CIPhotoEffectChrome"
        case .instant: return "CIPhotoEffectInstant"
        case .noir: return "CIPhotoEffectNoir"
        }
    }
}

struct PhotoAdjustments: Equatable {
    var look = FilmLook.original
    var contrast = 1.0
    var brightness = 0.0
    var saturation = 1.0

    fileprivate func apply(to frame: CGImage) -> CIImage {
        var image = CIImage(cgImage: frame)
        if let filter = look.filter { image = image.applyingFilter(filter) }
        if contrast != 1 || brightness != 0 || saturation != 1 {
            image = image.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: contrast,
                kCIInputBrightnessKey: brightness,
                kCIInputSaturationKey: saturation,
            ])
        }
        return image
    }
}

struct ExistingShot {
    let published: CGImage
    let frames: [CGImage]
    let centerJPEG: Data
}

actor PhotoProcessor {
    static let shared = PhotoProcessor()
    private let context = CIContext(options: [.cacheIntermediates: false])

    func load(main: URL, film: [URL]) async throws -> ExistingShot {
        guard film.count == 5 else { throw CocoaError(.fileReadCorruptFile) }
        func read(_ data: Data) throws -> CGImage {
            guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]),
                  let image = context.createCGImage(source, from: source.extent)
            else { throw CocoaError(.fileReadCorruptFile) }
            return image
        }
        let current = try await MediaLoader.data(main)
        var frames: [CGImage] = []
        var center = Data()
        for (index, url) in film.enumerated() {
            try Task.checkCancellation()
            let data = try await MediaLoader.data(url)
            if index == 2 { center = data }
            frames.append(try read(data))
        }
        return try ExistingShot(published: read(current), frames: frames, centerJPEG: center)
    }

    func preview(_ frame: CGImage, settings: PhotoAdjustments, thumbnail: Bool = false) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        var image = settings.apply(to: frame)
        if thumbnail {
            let ratio = min(1, 200 / image.extent.height)
            image = image.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
        }
        return context.createCGImage(image, from: image.extent)
    }

    private func jpeg(_ image: CIImage) throws -> Data {
        guard let data = context.jpegRepresentation(of: image, colorSpace: CGColorSpaceCreateDeviceRGB(),
                                                    options: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    func encode(_ frames: [CGImage], settings: PhotoAdjustments) throws -> (main: Data, film: [Data]) {
        // Never derive film data from the public render, even for its middle frame.
        let film = try frames.map { try jpeg(CIImage(cgImage: $0)) }
        let main = try settings == PhotoAdjustments() ? film[2] : jpeg(settings.apply(to: frames[2]))
        return (main, film)
    }

    func replacement(for shot: ExistingShot, settings: PhotoAdjustments) throws -> Data? {
        // Preserve the published file for caption-only changes. All other edits start
        // from the unfiltered center, including after several successive saves.
        if settings.look == .published { return nil }
        if settings == PhotoAdjustments() { return shot.centerJPEG }
        return try jpeg(settings.apply(to: shot.frames[2]))
    }
}
