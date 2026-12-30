import CoreImage
import SwiftUI

/// Effects that do more than change the colours: they find the person, or move. They are worked out once, with the part
/// that is done on the screen, and from then on the studio holds the result like any photo or film.
enum PhotoEffect: String, CaseIterable, Identifiable, Codable, Sendable {
    case depth, outline, echo, clones, colour, portrait, pulse, glitch, disco, waves, mirrors, old, snow, sparks, light
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .depth: "3D"
        case .outline: "Kontur"
        case .echo: "Echo"
        case .clones: "Klony"
        case .colour: "Kolor na mnie"
        case .portrait: "Portret"
        case .pulse: "Puls"
        case .glitch: "Zakłócenia"
        case .disco: "Disco"
        case .waves: "Fale"
        case .mirrors: "Kalejdoskop"
        case .old: "Stary film"
        case .snow: "Śnieg"
        case .sparks: "Iskry"
        case .light: "Blask"
        }
    }

    var needsPerson: Bool { [.depth, .outline, .echo, .clones, .colour, .portrait].contains(self) }
    /// A photo with one of these becomes a short film.
    var moves: Bool { self != .colour && self != .portrait }
    /// The moment that stands for all of it.
    static let pose = 1.15
}

private extension CIImage {
    func scaled(_ scale: CGFloat, about point: CGPoint) -> CIImage {
        transformed(by: CGAffineTransform(translationX: point.x, y: point.y).scaledBy(x: scale, y: scale)
            .translatedBy(x: -point.x, y: -point.y))
    }

    func moved(_ x: CGFloat, _ y: CGFloat = 0) -> CIImage { transformed(by: CGAffineTransform(translationX: x, y: y)) }

    func faded(_ alpha: CGFloat) -> CIImage {
        applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)])
    }

    func exposed(_ value: CGFloat) -> CIImage { applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: value]) }

    /// Each colour of the picture times its share.
    func shares(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CIImage {
        applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: red, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: green, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: blue, w: 0)])
    }

    /// A picture of greys in one colour.
    func painted(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CIImage {
        applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: red, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: green, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: blue, y: 0, z: 0, w: 0)])
    }

    func over(_ filter: String, _ back: CIImage) -> CIImage {
        applyingFilter(filter, parameters: [kCIInputBackgroundImageKey: back])
    }

    func shown(where mask: CIImage, over back: CIImage) -> CIImage {
        applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: back, kCIInputMaskImageKey: mask])
    }
}

/// One effect at work on the frames of a photo or a film.
struct EffectStage: @unchecked Sendable {
    let effect: PhotoEffect
    /// Where the person is in a photo. In a film they are looked for in every frame.
    var mask: CIImage?
    var finder: PersonFinder?

    private static func chance(_ number: Int) -> CGFloat {
        let value = sin(Double(number) * 12.9898 + 4.1414) * 43758.5453
        return CGFloat(value - value.rounded(.down))
    }

    /// 0...1 and back, once in three seconds, so that six seconds of a photo go round without a jump.
    private func swing(_ time: Double) -> CGFloat { CGFloat(0.5 - 0.5 * cos(2 * Double.pi * time / 3)) }

    func apply(to image: CIImage, at time: Double) -> CIImage {
        let all = image.extent, width = all.width, height = all.height
        let middle = CGPoint(x: all.midX, y: all.minY + height * 0.35)
        let clear = CIImage(color: .clear).cropped(to: all)
        var person: CIImage?
        if effect.needsPerson {
            guard let found = mask ?? finder?.mask(image) else { return image }
            person = found
        }
        let made: CIImage
        switch effect {
        case .depth:
            guard let person else { return image }
            let near = swing(time)
            let front = image.shown(where: person, over: clear).scaled(1.02 + 0.17 * near, about: middle)
            let back = image.scaled(1.02 + 0.05 * near, about: middle).clampedToExtent().applyingGaussianBlur(sigma: width * 0.003)
            made = front.composited(over: back)
        case .outline:
            guard let person else { return image }
            let turn = 2 * Double.pi * time / 3
            let red = CGFloat(0.6 + 0.4 * cos(turn)), green = CGFloat(0.45 + 0.4 * cos(turn - 2.1)), blue = CGFloat(0.65 + 0.35 * cos(turn - 4.2))
            let grown = person.applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: width * 0.008]).cropped(to: all)
            let line = grown.over("CIDifferenceBlendMode", person).cropped(to: all).painted(red, green, blue)
            let glow = line.clampedToExtent().applyingGaussianBlur(sigma: width * 0.016).cropped(to: all).shares(2.4, 2.4, 2.4)
            let scene = image.shown(where: person, over: image.exposed(-1.3))
            made = line.over("CIAdditionCompositing", glow.over("CIAdditionCompositing", scene)).applyingFilter("CIColorClamp")
        case .echo:
            guard let person else { return image }
            let wide = 0.35 + 0.65 * swing(time), front = image.shown(where: person, over: clear)
            var scene = image.exposed(-0.4)
            for step in [4, 3, 2, 1] {
                let far = CGFloat(step)
                scene = front.applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: far * 0.75])
                    .scaled(1 + far * 0.13 * wide, about: middle).faded(0.62 - far * 0.1).composited(over: scene)
            }
            made = front.composited(over: scene)
        case .clones:
            guard let person else { return image }
            let out = swing(time), front = image.shown(where: person, over: clear)
            let floor = CGPoint(x: all.midX, y: all.minY)
            var scene = image
            for (far, size) in [(CGFloat(0.5), CGFloat(0.78)), (0.27, 0.9)] {
                for side in [CGFloat(-1), 1] {
                    scene = front.scaled(1 - (1 - size) * out, about: floor).moved(side * far * width * out).composited(over: scene)
                }
            }
            made = front.composited(over: scene)
        case .colour:
            guard let person else { return image }
            made = image.shown(where: person, over: image.applyingFilter("CIPhotoEffectNoir"))
        case .portrait:
            guard let person else { return image }
            made = image.shown(where: person, over: image.clampedToExtent().applyingGaussianBlur(sigma: width * 0.02).cropped(to: all))
        case .pulse:
            let beat = (time / 0.6).truncatingRemainder(dividingBy: 1), hit = CGFloat(exp(-5 * beat))
            made = split(image.scaled(1 + 0.1 * hit, about: CGPoint(x: all.midX, y: all.midY)), hit * width * 0.008)
        case .glitch:
            made = glitched(image, at: time)
        case .disco:
            let turn = 2 * Double.pi * time / 3
            var scene = image.applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: turn]).exposed(-0.5)
            let lamps: [(Double, CIColor)] = [(0, CIColor(red: 1, green: 0.15, blue: 0.6, alpha: 0.8)),
                                              (2.1, CIColor(red: 0.1, green: 0.6, blue: 1, alpha: 0.8)), (4.2, CIColor(red: 1, green: 0.8, blue: 0.1, alpha: 0.7))]
            for (shift, colour) in lamps {
                let x = all.midX + width * 0.42 * CGFloat(cos(turn + shift)), y = all.midY + height * 0.38 * CGFloat(sin(2 * turn + shift))
                scene = lamp(CGPoint(x: x, y: y), width * 0.42, colour).cropped(to: all).over("CIScreenBlendMode", scene)
            }
            made = scene
        case .waves:
            guard let stripes = CIFilter(name: "CIStripesGenerator", parameters: [
                kCIInputCenterKey: CIVector(x: width * CGFloat(time / 3), y: 0), "inputColor0": CIColor.black, "inputColor1": CIColor.white,
                kCIInputWidthKey: width / 12, kCIInputSharpnessKey: 0])?.outputImage else { return image }
            let bands = stripes
                .transformed(by: CGAffineTransform(rotationAngle: .pi / 2)).cropped(to: all)
                .clampedToExtent().applyingGaussianBlur(sigma: width * 0.02).cropped(to: all)
            made = image.clampedToExtent().applyingFilter("CIDisplacementDistortion", parameters: [
                "inputDisplacementImage": bands, kCIInputScaleKey: width * 0.07])
        case .mirrors:
            made = image.clampedToExtent().applyingFilter("CIKaleidoscope", parameters: [
                "inputCount": 6, kCIInputCenterKey: CIVector(x: all.midX, y: all.midY), kCIInputAngleKey: 0.5 * sin(2 * Double.pi * time / 3)])
        case .old:
            let step = Int(time * 12)
            var tone = PhotoAdjustments()
            tone.look = .sepia
            tone.light = Double(Self.chance(step)) * 0.28 - 0.1
            tone.contrast = 0.3
            tone.vignette = 0.9
            tone.grain = 0.85
            let shaken = image.clampedToExtent().moved(0, (Self.chance(step + 7) - 0.5) * height * 0.008).cropped(to: all)
            var scene = tone.apply(to: shaken, frame: step)
            for scratch in 0..<2 where Self.chance(step / 3 + scratch * 31) > 0.45 {
                let x = all.minX + Self.chance(step / 3 + scratch * 17) * width
                scene = CIImage(color: CIColor(red: 1, green: 0.95, blue: 0.85, alpha: 0.35))
                    .cropped(to: CGRect(x: x, y: all.minY, width: max(1, width * 0.0016), height: height)).composited(over: scene)
            }
            made = scene
        case .snow, .sparks:
            guard let bits = bits(all.size, at: time) else { return image }
            made = bits.moved(all.minX, all.minY).composited(over: effect == .snow ? image.exposed(-0.2) : image.exposed(-0.35))
        case .light:
            let way = CGFloat((time / 3).truncatingRemainder(dividingBy: 1)), strong = sin(.pi * way)
            let warm = lamp(CGPoint(x: all.minX + width * (1.6 * way - 0.3), y: all.minY + height * 0.82), width * 0.85,
                            CIColor(red: 1, green: 0.5, blue: 0.12, alpha: 0.95 * strong)).cropped(to: all)
            let pink = lamp(CGPoint(x: all.maxX - width * (1.6 * way - 0.3), y: all.minY + height * 0.15), width * 0.7,
                            CIColor(red: 1, green: 0.15, blue: 0.4, alpha: 0.7 * strong)).cropped(to: all)
            made = pink.over("CIScreenBlendMode", warm.over("CIScreenBlendMode", image))
        }
        return made.cropped(to: all)
    }

    private func lamp(_ point: CGPoint, _ radius: CGFloat, _ colour: CIColor) -> CIImage {
        CIFilter(name: "CIRadialGradient", parameters: [
            kCIInputCenterKey: CIVector(cgPoint: point), "inputRadius0": 0, "inputRadius1": radius, "inputColor0": colour,
            "inputColor1": CIColor(red: colour.red, green: colour.green, blue: colour.blue, alpha: 0)])?.outputImage ?? CIImage.empty()
    }

    /// The colours slip apart.
    private func split(_ image: CIImage, _ slip: CGFloat) -> CIImage {
        guard slip > 0.5 else { return image }
        let wide = image.clampedToExtent()
        return wide.moved(slip).shares(1, 0, 0).over("CIAdditionCompositing", wide.moved(-slip).shares(0, 1, 1))
            .applyingFilter("CIColorClamp")
    }

    private func glitched(_ image: CIImage, at time: Double) -> CIImage {
        let all = image.extent, step = Int(time * 12), part = time.truncatingRemainder(dividingBy: 1.5)
        let wild = part > 0.9
        var scene = split(image, all.width * (wild ? 0.018 : 0.004)).cropped(to: all)
        guard wild else { return scene }
        let slipped = scene.clampedToExtent()
        for band in 0..<6 {
            let seed = step * 7 + band * 13
            let y = all.minY + Self.chance(seed) * all.height, high = (0.015 + 0.07 * Self.chance(seed + 1)) * all.height
            let shift = (Self.chance(seed + 2) - 0.5) * all.width * 0.3
            scene = slipped.moved(shift).cropped(to: CGRect(x: all.minX, y: y, width: all.width, height: high)).composited(over: scene)
        }
        return scene
    }

    /// Snow and sparks are drawn, half as large as the picture.
    private func bits(_ size: CGSize, at time: Double) -> CIImage? {
        let width = Int(size.width / 2), height = Int(size.height / 2)
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let pen = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let w = CGFloat(width), h = CGFloat(height)
        for number in 0..<(effect == .snow ? 110 : 46) {
            let a = Self.chance(number * 3), b = Self.chance(number * 3 + 1), c = Self.chance(number * 3 + 2)
            if effect == .snow {
                let rounds = Double(1 + Int(c * 3))
                let fallen = (Double(b) + time / 6 * rounds).truncatingRemainder(dividingBy: 1)
                let x = (a + 0.025 * CGFloat(sin(2 * Double.pi * (time / 3 + Double(b))))) * w, radius = (0.003 + 0.009 * c) * w
                pen.setFillColor(red: 1, green: 1, blue: 1, alpha: 0.55 + 0.4 * c)
                pen.fillEllipse(in: CGRect(x: x - radius, y: (1.05 - 1.1 * CGFloat(fallen)) * h - radius, width: radius * 2, height: radius * 2))
            } else {
                let life = (time / 1.5 + Double(c)).truncatingRemainder(dividingBy: 1), bright = CGFloat(pow(sin(Double.pi * life), 2))
                let far = (0.012 + 0.035 * c) * w * bright, x = a * w, y = (b + 0.06 * CGFloat(life)) * h
                guard far > 0.5 else { continue }
                pen.setFillColor(red: 1, green: 0.86, blue: 0.45, alpha: bright)
                pen.move(to: CGPoint(x: x, y: y + far))
                for corner in 1..<8 {
                    let turn = Double.pi / 2 + Double(corner) * Double.pi / 4, reach = corner % 2 == 0 ? far : far * 0.2
                    pen.addLine(to: CGPoint(x: x + CGFloat(cos(turn)) * reach, y: y + CGFloat(sin(turn)) * reach))
                }
                pen.closePath()
                pen.fillPath()
            }
        }
        guard let drawn = pen.makeImage() else { return nil }
        return CIImage(cgImage: drawn).transformed(by: CGAffineTransform(scaleX: size.width / w, y: size.height / h))
    }
}

enum EffectProblem: Error { case nobody }

enum EffectMaker {
    struct Made: Equatable, Sendable {
        let id = UUID()
        let effect: PhotoEffect
        let length: Double
        let photo: CGImage
        let film: FilmFile?
        static func == (one: Made, other: Made) -> Bool { one.id == other.id }
    }

    /// A photo becomes a film as long as asked for, unless nothing in the effect moves; a film stays as long as it is.
    static func make(_ effect: PhotoEffect, shot: CapturedShot, length: Double,
                     progress: @escaping @Sendable (Double) -> Void) async throws -> Made {
        let photo = shot.photo, isFilm = shot.film != nil
        let first = Task.detached(priority: .userInitiated) { () throws -> (stage: EffectStage, picture: CGImage) in
            let context = CIContext(options: [.cacheIntermediates: false])
            let source = CIImage(cgImage: photo)
            var stage = EffectStage(effect: effect)
            if effect.needsPerson {
                let mask = PersonFinder(.accurate).mask(source)?.insertingIntermediate(cache: true)
                // Somebody can come into a film later than its first picture.
                if !isFilm { guard let mask, share(mask, context) > 0.008 else { throw EffectProblem.nobody } }
                stage.mask = mask
            }
            let shown = stage.apply(to: source, at: effect.moves ? PhotoEffect.pose : 0)
            guard let picture = context.createCGImage(shown, from: source.extent) else { throw LibraryError.incomplete }
            return (stage, picture)
        }
        let begun = try await withTaskCancellationHandler { try await first.value } onCancel: { first.cancel() }
        try Task.checkCancellation()
        guard isFilm || effect.moves else { return Made(effect: effect, length: 0, photo: begun.picture, film: nil) }
        progress(0.04)
        var stage = begun.stage
        let base: FilmFile
        if let film = shot.film {
            base = film
            stage.mask = nil
            if effect.needsPerson { stage.finder = PersonFinder(.balanced) }
        } else {
            base = try await StillFilm.make(photo, length: length, rate: 30)
        }
        defer { if !isFilm { base.discard() } }
        let made = try await FilmRenderer.render(FilmRecipe(film: base, adjustments: PhotoAdjustments(), overlay: nil, keepsSound: base.sound,
                                                            effect: stage, master: true)) { progress(0.04 + $0 * 0.96) }
        try Task.checkCancellation()
        let url = FilmFile.newURL()
        try made.data.write(to: url)
        return Made(effect: effect, length: length, photo: begun.picture, film: FilmFile(url: url, length: made.length, sound: made.sound))
    }

    /// How much of the picture is taken by somebody.
    private static func share(_ mask: CIImage, _ context: CIContext) -> Double {
        let mean = mask.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: mask.extent)])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(mean, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: mean.extent.minX, y: mean.extent.minY, width: 1, height: 1),
                       format: .RGBA8, colorSpace: nil)
        return Double(pixel[0]) / 255
    }

    #if DEBUG
    /// All of them on one picture, with a made-up person, for the pictures of tools/screens.sh.
    static func sheet(_ photo: CGImage) -> CGImage? {
        let context = CIContext(), across = 4, small = CGSize(width: 270, height: 337)
        let whole = CIImage(cgImage: photo)
        let source = whole.transformed(by: CGAffineTransform(scaleX: small.width / whole.extent.width, y: small.height / whole.extent.height))
            .cropped(to: CGRect(origin: .zero, size: small))
        let drawn = UIGraphicsImageRenderer(size: small).image { pen in
            UIColor.black.setFill()
            pen.fill(CGRect(origin: .zero, size: small))
            UIColor.white.setFill()
            pen.cgContext.fillEllipse(in: CGRect(x: 100, y: 90, width: 70, height: 90))
            pen.cgContext.fillEllipse(in: CGRect(x: 60, y: 175, width: 150, height: 300))
        }
        guard let shape = drawn.cgImage else { return nil }
        let figure = CIImage(cgImage: shape)
        let mask = figure.transformed(by: CGAffineTransform(scaleX: small.width / figure.extent.width, y: small.height / figure.extent.height))
            .cropped(to: source.extent)
        var result = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: small.width * 4, height: small.height * 4))
        for (index, effect) in PhotoEffect.allCases.enumerated() {
            let place = CGAffineTransform(translationX: CGFloat(index % across) * small.width, y: CGFloat(3 - index / across) * small.height)
            result = EffectStage(effect: effect, mask: mask).apply(to: source, at: PhotoEffect.pose).transformed(by: place).composited(over: result)
        }
        return context.createCGImage(result, from: result.extent)
    }
    #endif
}

/// Small pictures of the effects for choosing one. Where the person is, is looked up once for all of them.
actor EffectThumbs {
    static let shared = EffectThumbs()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var known: (photo: CGImage, source: CIImage, mask: CIImage?)?

    func picture(_ effect: PhotoEffect, of photo: CGImage) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if known?.photo !== photo {
            let whole = CIImage(cgImage: photo), ratio = min(1, 260 / whole.extent.height)
            let source = whole.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
            known = (photo, source, PersonFinder(.balanced).mask(source))
        }
        guard let known else { return nil }
        return context.createCGImage(EffectStage(effect: effect, mask: known.mask).apply(to: known.source, at: PhotoEffect.pose),
                                     from: known.source.extent.integral)
    }
}

/// The next filter coming in from the side while a finger pushes it, for the frames of a film.
final class FilterWipe: @unchecked Sendable {
    private let lock = NSLock()
    private var now: (look: FilmLook, slide: CGFloat)?

    var value: (look: FilmLook, slide: CGFloat)? {
        get { lock.lock(); defer { lock.unlock() }; return now }
        set { lock.lock(); now = newValue; lock.unlock() }
    }

    /// The part of the picture that already has the next look.
    static func part(_ slide: CGFloat, of all: CGRect) -> CGRect {
        let wide = min(1, abs(slide)) * all.width
        return CGRect(x: slide < 0 ? all.maxX - wide : all.minX, y: all.minY, width: wide, height: all.height)
    }
}
