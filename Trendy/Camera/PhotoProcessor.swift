import SwiftUI
import CoreImage
import ImageIO

enum FilmLook: String, Codable, CaseIterable, Sendable {
    case original = "Oryginał"
    case chrome = "Chrom"
    case instant = "Retro"
    case transfer = "Ciepły"
    case fade = "Blady"
    case process = "Proces"
    case tonal = "Tonal"
    case mono = "Mono"
    case noir = "Noir"
    case golden = "Złoty"
    case cold = "Chłodny"
    case sepia = "Sepia"
    case dream = "Sen"
    case sunset = "Zachód"
    case neon = "Neon"
    case tape = "Kaseta"
    case comic = "Komiks"
    case poster = "Plakat"
    case pixels = "Piksele"
    case mirror = "Lustro"

    fileprivate var filter: String? {
        switch self {
        case .original: return nil
        case .chrome: return "CIPhotoEffectChrome"
        case .instant: return "CIPhotoEffectInstant"
        case .transfer: return "CIPhotoEffectTransfer"
        case .fade: return "CIPhotoEffectFade"
        case .process: return "CIPhotoEffectProcess"
        case .tonal: return "CIPhotoEffectTonal"
        case .mono: return "CIPhotoEffectMono"
        case .noir: return "CIPhotoEffectNoir"
        default: return nil
        }
    }

    /// Those that are more than one filter of the system.
    fileprivate func effect(on image: CIImage) -> CIImage {
        let extent = image.extent
        func matrix(_ source: CIImage, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, lift: CIVector = CIVector(x: 0, y: 0, z: 0, w: 0)) -> CIImage {
            source.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0), "inputBiasVector": lift])
        }
        func tones(_ dark: CIColor, _ bright: CIColor) -> CIImage {
            image.applyingFilter("CIFalseColor", parameters: ["inputColor0": dark, "inputColor1": bright])
        }
        switch self {
        case .golden:
            return matrix(image, 1.12, 1.02, 0.82, lift: CIVector(x: 0.03, y: 0.015, z: 0, w: 0))
                .applyingFilter("CIVibrance", parameters: ["inputAmount": 0.35])
        case .cold:
            return matrix(image, 0.9, 1.0, 1.14, lift: CIVector(x: 0, y: 0.01, z: 0.03, w: 0))
        case .sepia:
            return image.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.85])
        case .dream:
            return image.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 0.9, kCIInputSaturationKey: 1.12, kCIInputBrightnessKey: 0.03])
                .clampedToExtent()
                .applyingFilter("CIBloom", parameters: [kCIInputRadiusKey: extent.height * 0.022, kCIInputIntensityKey: 0.75])
                .cropped(to: extent)
        case .sunset:
            return tones(CIColor(red: 0.13, green: 0.04, blue: 0.27), CIColor(red: 1, green: 0.78, blue: 0.45))
        case .neon:
            return tones(CIColor(red: 0.05, green: 0.02, blue: 0.3), CIColor(red: 0.45, green: 1, blue: 0.95))
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.15, kCIInputSaturationKey: 1.4])
        case .tape:
            // The colours slip apart, as on a worn cassette.
            let slip = extent.width * 0.007
            let wide = image.clampedToExtent()
            let red = matrix(wide.transformed(by: CGAffineTransform(translationX: slip, y: 0)), 1, 0, 0)
            let rest = matrix(wide.transformed(by: CGAffineTransform(translationX: -slip, y: 0)), 0, 1, 1)
            return red.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: rest]).cropped(to: extent)
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.06, kCIInputSaturationKey: 0.85])
        case .comic:
            return image.applyingFilter("CIComicEffect").cropped(to: extent)
        case .poster:
            return image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.4])
                .applyingFilter("CIColorPosterize", parameters: ["inputLevels": 5])
        case .pixels:
            return image.clampedToExtent().applyingFilter("CIPixellate", parameters: [
                kCIInputScaleKey: max(2, extent.width / 56), kCIInputCenterKey: CIVector(x: extent.minX, y: extent.minY)]).cropped(to: extent)
        case .mirror:
            // The left half twice, face to face.
            let half = image.cropped(to: CGRect(x: extent.minX, y: extent.minY, width: extent.width / 2, height: extent.height))
            return half.transformed(by: CGAffineTransform(translationX: 2 * extent.midX, y: 0).scaledBy(x: -1, y: 1)).composited(over: image)
        default: return image
        }
    }
}

/// Own finishing touches. 0 leaves the photo as it is; the first four go both ways (-1...1), the others only up (0...1).
struct PhotoAdjustments: Codable, Equatable, Sendable {
    var look = FilmLook.original
    var light = 0.0
    var contrast = 0.0
    var color = 0.0
    var warmth = 0.0
    var vignette = 0.0
    var glow = 0.0
    var grain = 0.0

    /// `frame` counts the frames of a film, so that its grain moves as it does on real film.
    func apply(to source: CIImage, frame: Int = 0) -> CIImage {
        let extent = source.extent
        var image = source
        if let filter = look.filter { image = image.applyingFilter(filter) } else { image = look.effect(on: image) }
        if light != 0 {
            image = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: light * 1.1])
        }
        if contrast != 0 || color != 0 {
            image = image.applyingFilter("CIColorControls", parameters: [
                kCIInputContrastKey: 1 + contrast * 0.28,
                kCIInputSaturationKey: color < 0 ? 1 + color : 1 + color * 0.8,
            ])
        }
        if warmth != 0 {
            let shift = CGFloat(warmth) * 0.14
            image = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1 + shift, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1 - shift, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
        }
        if glow > 0 {
            image = image.applyingFilter("CIBloom", parameters: [
                kCIInputRadiusKey: extent.height * 0.012,
                kCIInputIntensityKey: glow * 0.95,
            ]).cropped(to: extent)
        }
        if vignette > 0 {
            image = image.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: vignette * 1.3,
                kCIInputRadiusKey: 1.6,
            ])
        }
        if grain > 0, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage {
            let speckle = noise
                .transformed(by: CGAffineTransform(translationX: CGFloat(frame * 37 % 211), y: CGFloat(frame * 53 % 197)))
                .cropped(to: extent).applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(grain) * 0.48),
            ])
            image = speckle.applyingFilter("CISoftLightBlendMode",
                                           parameters: [kCIInputBackgroundImageKey: image])
        }
        return image.cropped(to: extent)
    }
}

actor PhotoProcessor {
    static let shared = PhotoProcessor()
    private let context = CIContext(options: [.cacheIntermediates: false])

    func preview(_ frame: CGImage, settings: PhotoAdjustments, thumbnail: Bool = false) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        var source = CIImage(cgImage: frame)
        if thumbnail {
            let ratio = min(1, 200 / source.extent.height)
            source = source.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
        }
        let image = settings.apply(to: source)
        return context.createCGImage(image, from: image.extent)
    }

    /// A small JPEG (long side 720 px) shown while the full photo is still on its way.
    func thumbnail(from data: Data, maxSide: CGFloat = 720) -> Data? {
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]),
              source.extent.width > 0, source.extent.height > 0 else { return nil }
        let ratio = min(1, maxSide / max(source.extent.width, source.extent.height))
        let image = source.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        return context.jpegRepresentation(of: image, colorSpace: CGColorSpaceCreateDeviceRGB(),
                                          options: [quality: 0.78])
    }

    private func jpeg(_ image: CIImage) throws -> Data {
        guard let data = context.jpegRepresentation(of: image, colorSpace: CGColorSpaceCreateDeviceRGB(),
                                                    options: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    /// `overlay` is what was drawn and stuck on: it lies over the finished photo, untouched by the filters.
    func encode(_ photo: CGImage, settings: PhotoAdjustments, overlay: CGImage?) throws -> Data {
        var image = settings.apply(to: CIImage(cgImage: photo))
        if let overlay {
            let extent = image.extent
            let layer = CIImage(cgImage: overlay)
            image = layer.transformed(by: CGAffineTransform(scaleX: extent.width / layer.extent.width,
                                                            y: extent.height / layer.extent.height))
                .composited(over: image).cropped(to: extent)
        }
        return try jpeg(image)
    }
}
