import SwiftUI

/// What a person puts on the photo: things drawn with a finger, and stickers (words, emoji, our own). Everything is
/// measured in parts of the photo, so it lies in the same place on the small preview and on the published picture.
struct Artwork: Codable, Equatable {
    var strokes: [PenStroke] = []
    var stickers: [Sticker] = []
    var isEmpty: Bool { strokes.isEmpty && stickers.isEmpty }
    var moves: Bool { stickers.contains(where: \.moves) }
    /// Only what stands still.
    var still: Artwork { Artwork(strokes: strokes, stickers: stickers.filter { !$0.moves }) }
}

enum Brush: String, Codable, CaseIterable, Identifiable {
    case pen, marker, neon
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .pen: "Pisak"
        case .marker: "Marker"
        case .neon: "Neon"
        }
    }

    var symbol: String {
        switch self {
        case .pen: "pencil.tip"
        case .marker: "highlighter"
        case .neon: "lightbulb.max"
        }
    }
}

struct PenStroke: Codable, Equatable {
    var brush: Brush
    var ink: Int
    /// The width as a part of the width of the photo.
    var width: CGFloat
    /// 0...1 across and down the photo.
    var points: [CGPoint]
}

enum Ink {
    static let colors: [Color] = [
        .white, .black, Color(red: 0.0, green: 0.58, blue: 0.96), Color(red: 0.25, green: 0.78, blue: 0.55),
        Color(red: 1.0, green: 0.84, blue: 0.04), Color(red: 1.0, green: 0.55, blue: 0.1), Color(red: 0.95, green: 0.23, blue: 0.25),
        Color(red: 1.0, green: 0.42, blue: 0.68), Color(red: 0.62, green: 0.36, blue: 0.95), Color(red: 0.55, green: 0.36, blue: 0.24),
    ]
    static func color(_ index: Int) -> Color { colors[min(max(0, index), colors.count - 1)] }
    /// What can be read on a plate of this colour.
    static func onPlate(_ index: Int) -> Color { [0, 4].contains(index) ? .black : .white }
}

enum Lettering: String, Codable, CaseIterable, Identifiable {
    case bold, round, serif, typewriter, hand
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .bold: "Mocny"
        case .round: "Miękki"
        case .serif: "Gazeta"
        case .typewriter: "Maszyna"
        case .hand: "Odręczny"
        }
    }

    func font(_ size: CGFloat) -> Font {
        switch self {
        case .bold: .system(size: size, weight: .heavy)
        case .round: .system(size: size, weight: .bold, design: .rounded)
        case .serif: .system(size: size, weight: .semibold, design: .serif)
        case .typewriter: .system(size: size, weight: .medium, design: .monospaced)
        case .hand: .custom("Noteworthy-Bold", fixedSize: size)
        }
    }
}

struct Sticker: Identifiable, Equatable {
    enum Content: Codable, Equatable {
        case text(String, Lettering, ink: Int, plate: Bool)
        case emoji(String)
        case logo
        case date(Date, Int)
        case time(Date, Int)
        case place(String, Int)
        /// One of our own that moves, by its name. A photo with one of them is published as a short film.
        case moving(String)

        /// How many ways each of them can look; a tap on a chosen one goes to the next.
        static let looks = 3
        static let placeLooks = 6

        var restyled: Content? {
            switch self {
            case .date(let day, let look): .date(day, (look + 1) % Self.looks)
            case .time(let time, let look): .time(time, (look + 1) % Self.looks)
            case .place(let name, let look): .place(name, (look + 1) % Self.placeLooks)
            case .text, .emoji, .logo, .moving: nil
            }
        }
    }

    var id = UUID()
    var content: Content
    var center = CGPoint(x: 0.5, y: 0.45)
    var scale: CGFloat = 1
    var angle: Angle = .zero

    var moves: Bool { if case .moving = content { return true } else { return false } }
}

extension Sticker: Codable {
    private enum Key: String, CodingKey { case id, content, x, y, scale, turn }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        self.init(id: try box.decode(UUID.self, forKey: .id), content: try box.decode(Content.self, forKey: .content),
                  center: CGPoint(x: try box.decode(Double.self, forKey: .x), y: try box.decode(Double.self, forKey: .y)),
                  scale: CGFloat(try box.decode(Double.self, forKey: .scale)), angle: .radians(try box.decode(Double.self, forKey: .turn)))
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: Key.self)
        try box.encode(id, forKey: .id)
        try box.encode(content, forKey: .content)
        try box.encode(Double(center.x), forKey: .x)
        try box.encode(Double(center.y), forKey: .y)
        try box.encode(Double(scale), forKey: .scale)
        try box.encode(angle.radians, forKey: .turn)
    }
}

/// One sticker, on a photo `unit` points wide.
struct StickerFace: View {
    let sticker: Sticker
    let unit: CGFloat
    /// It moves, if it can; otherwise it is as at one good moment.
    var live = false
    /// The side of a moving one in parts of the photo.
    static let moving: CGFloat = 0.4

    /// Words are broken into lines here and not by the space there is, so the sticker is exactly as big as what it
    /// says and looks the same on every screen.
    static func wrapped(_ words: String, at limit: Int = 16) -> String {
        words.components(separatedBy: "\n").map { line in
            var rows = [""]
            for word in line.split(separator: " ", omittingEmptySubsequences: false).map(String.init) {
                let last = rows[rows.count - 1]
                if last.isEmpty { rows[rows.count - 1] = word }
                else if last.count + 1 + word.count <= limit { rows[rows.count - 1] = last + " " + word }
                else { rows.append(word) }
            }
            return rows.joined(separator: "\n")
        }
        .joined(separator: "\n")
    }

    var body: some View {
        let s = unit * sticker.scale
        switch sticker.content {
        case .text(let words, let lettering, let ink, let plate):
            Text(verbatim: Self.wrapped(words))
                .font(lettering.font(s * 0.085))
                .foregroundStyle(plate ? Ink.onPlate(ink) : Ink.color(ink))
                .multilineTextAlignment(.center)
                .padding(.horizontal, s * 0.036).padding(.vertical, s * 0.018)
                .background {
                    if plate { RoundedRectangle(cornerRadius: s * 0.03, style: .continuous).fill(Ink.color(ink)) }
                }
                .shadow(color: .black.opacity(plate ? 0 : 0.35), radius: s * 0.008, y: s * 0.003)
                .fixedSize()
        case .emoji(let sign):
            Text(verbatim: sign).font(.system(size: s * 0.2)).fixedSize()
        case .logo:
            Wordmark()
                .frame(width: s * 0.34, height: s * 0.085)
                .foregroundStyle(.white)
                .padding(.horizontal, s * 0.045).padding(.vertical, s * 0.035)
                .background(.black, in: Capsule())
        case .date(let day, let look): DateFace(day: day, look: look, s: s)
        case .time(let time, let look): TimeFace(time: time, look: look, s: s)
        case .place(let name, let look): PlaceFace(name: name, look: look, s: s)
        case .moving(let id):
            if live { LiveMovingFace(id: id, side: s * Self.moving) }
            else { MovingFace(id: id, time: MovingSticker.pose, side: s * Self.moving) }
        }
    }
}

private struct DateFace: View {
    let day: Date
    let look: Int
    let s: CGFloat

    var body: some View {
        switch look {
        case 1:
            VStack(spacing: -s * 0.012) {
                Text(verbatim: day.formatted(.dateTime.weekday(.wide)).uppercased()).font(.display(s * 0.095))
                Text(verbatim: day.formatted(.dateTime.day().month(.wide))).font(.system(size: s * 0.05, weight: .semibold))
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: s * 0.01, y: s * 0.004)
            .fixedSize()
        case 2:
            // A leaf of a calendar.
            VStack(spacing: 0) {
                Text(verbatim: day.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.system(size: s * 0.04, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: s * 0.2, height: s * 0.062).background(Color.brand)
                Text(verbatim: day.formatted(.dateTime.day()))
                    .font(.system(size: s * 0.11, weight: .heavy, design: .rounded)).monospacedDigit().foregroundStyle(.black)
                    .frame(width: s * 0.2, height: s * 0.138).background(.white)
            }
            .clipShape(RoundedRectangle(cornerRadius: s * 0.035, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: s * 0.012, y: s * 0.005)
        default:
            Text(verbatim: day.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits)))
                .font(.system(size: s * 0.062, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(red: 1, green: 0.6, blue: 0.2))
                .shadow(color: Color(red: 1, green: 0.35, blue: 0.05).opacity(0.8), radius: s * 0.012)
                .fixedSize()
        }
    }
}

private struct TimeFace: View {
    let time: Date
    let look: Int
    let s: CGFloat

    private var words: String { time.formatted(date: .omitted, time: .shortened) }

    var body: some View {
        switch look {
        case 1: dial
        case 2:
            // The figures of an alarm clock.
            Text(verbatim: words)
                .font(.system(size: s * 0.11, weight: .bold, design: .monospaced)).foregroundStyle(Color.brand)
                .padding(.horizontal, s * 0.04).padding(.vertical, s * 0.018)
                .background(.black, in: RoundedRectangle(cornerRadius: s * 0.035, style: .continuous))
                .fixedSize()
        default:
            Text(verbatim: words)
                .font(.system(size: s * 0.17, weight: .heavy, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: s * 0.01, y: s * 0.004)
                .fixedSize()
        }
    }

    private var dial: some View {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let minute = Double(parts.minute ?? 0), hour = Double((parts.hour ?? 0) % 12) + minute / 60
        let size = s * 0.27
        return ZStack {
            Circle().fill(.white)
            ForEach(0..<12, id: \.self) { mark in
                Capsule().fill(.black.opacity(mark % 3 == 0 ? 0.9 : 0.3))
                    .frame(width: size * 0.022, height: size * (mark % 3 == 0 ? 0.09 : 0.055))
                    .offset(y: -size * 0.41)
                    .rotationEffect(.degrees(Double(mark) * 30))
            }
            hand(size * 0.055, size * 0.24, .black, hour * 30)
            hand(size * 0.035, size * 0.36, Color.brand, minute * 6)
            Circle().fill(.black).frame(width: size * 0.08, height: size * 0.08)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.3), radius: s * 0.012, y: s * 0.005)
    }

    private func hand(_ width: CGFloat, _ length: CGFloat, _ color: Color, _ degrees: Double) -> some View {
        Capsule().fill(color).frame(width: width, height: length).offset(y: -length / 2).rotationEffect(.degrees(degrees))
    }
}

private struct PlaceFace: View {
    let name: String
    let look: Int
    let s: CGFloat

    var body: some View {
        let words = StickerFace.wrapped(name, at: 22)
        switch look {
        case 2:
            VStack(spacing: s * 0.008) {
                Image(systemName: "mappin.and.ellipse").font(.system(size: s * 0.07, weight: .bold)).foregroundStyle(Color.brand)
                Text(verbatim: words.uppercased()).font(.display(s * 0.075)).multilineTextAlignment(.center).foregroundStyle(.white)
            }
            .shadow(color: .black.opacity(0.4), radius: s * 0.01, y: s * 0.004)
            .fixedSize()
        case 3:
            HStack(spacing: s * 0.016) {
                Image(systemName: "location.fill").font(.system(size: s * 0.045, weight: .heavy))
                Text(verbatim: words.uppercased()).font(.display(s * 0.052)).multilineTextAlignment(.leading)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, s * 0.036).padding(.vertical, s * 0.022)
            .background(Color.brand, in: Capsule())
            .fixedSize()
        case 4:
            // A stamp in a passport.
            VStack(spacing: s * 0.006) {
                Text(verbatim: words.uppercased()).font(.system(size: s * 0.052, weight: .heavy, design: .monospaced)).multilineTextAlignment(.center)
                HStack(spacing: s * 0.012) {
                    Rectangle().frame(width: s * 0.06, height: s * 0.005)
                    Image(systemName: "airplane").font(.system(size: s * 0.036, weight: .bold))
                    Rectangle().frame(width: s * 0.06, height: s * 0.005)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, s * 0.036).padding(.vertical, s * 0.024)
            .overlay { RoundedRectangle(cornerRadius: s * 0.022, style: .continuous).strokeBorder(.white, lineWidth: s * 0.007) }
            .padding(s * 0.012)
            .overlay { RoundedRectangle(cornerRadius: s * 0.032, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: s * 0.003) }
            .shadow(color: .black.opacity(0.4), radius: s * 0.008, y: s * 0.003)
            .fixedSize()
        case 5:
            HStack(alignment: .firstTextBaseline, spacing: s * 0.014) {
                Image(systemName: "mappin").font(.system(size: s * 0.07, weight: .heavy)).foregroundStyle(Color.brand)
                Text(verbatim: words).font(.custom("Noteworthy-Bold", fixedSize: s * 0.085)).multilineTextAlignment(.leading).foregroundStyle(.white)
            }
            .shadow(color: .black.opacity(0.45), radius: s * 0.01, y: s * 0.004)
            .fixedSize()
        default:
            HStack(spacing: s * 0.015) {
                Image(systemName: "mappin.circle.fill").font(.system(size: s * 0.06, weight: .bold)).foregroundStyle(Color.brand)
                Text(verbatim: words).font(.system(size: s * 0.05, weight: .bold)).multilineTextAlignment(.leading)
                    .foregroundStyle(look == 1 ? .white : .black)
            }
            .padding(.leading, s * 0.02).padding(.trailing, s * 0.034).padding(.vertical, s * 0.016)
            .background(look == 1 ? AnyShapeStyle(.black.opacity(0.72)) : AnyShapeStyle(.white),
                        in: RoundedRectangle(cornerRadius: s * 0.045, style: .continuous))
            .fixedSize()
        }
    }
}

struct StrokesLayer: View {
    let strokes: [PenStroke]

    var body: some View {
        Canvas { context, size in
            for stroke in strokes { Self.draw(stroke, in: context, size: size) }
        }
        .allowsHitTesting(false)
    }

    private static func draw(_ stroke: PenStroke, in context: GraphicsContext, size: CGSize) {
        let points = stroke.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        guard let first = points.first else { return }
        let width = stroke.width * size.width
        let color = Ink.color(stroke.ink)
        // A dot is a line that goes nowhere; a line bends through the middles of its steps, so it has no corners.
        var path = Path()
        path.move(to: first)
        if points.count < 3 {
            path.addLine(to: points.count == 1 ? CGPoint(x: first.x + 0.1, y: first.y) : points[1])
        } else {
            for i in 1..<(points.count - 1) {
                let middle = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
                path.addQuadCurve(to: middle, control: points[i])
            }
            path.addLine(to: points[points.count - 1])
        }
        func style(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        switch stroke.brush {
        case .pen:
            context.stroke(path, with: .color(color), style: style(width))
        case .marker:
            context.stroke(path, with: .color(color.opacity(0.5)), style: style(width * 2.6))
        case .neon:
            var glow = context
            glow.addFilter(.shadow(color: color, radius: width * 1.3))
            glow.addFilter(.shadow(color: color, radius: width * 0.5))
            glow.stroke(path, with: .color(color), style: style(width * 1.15))
            context.stroke(path, with: .color(.white.opacity(0.92)), style: style(width * 0.55))
        }
    }
}

/// The whole of it, as it goes onto the published photo.
private struct ArtworkLayer: View {
    let art: Artwork
    let size: CGSize

    var body: some View {
        ZStack {
            StrokesLayer(strokes: art.strokes)
            ForEach(art.stickers) { sticker in
                StickerFace(sticker: sticker, unit: size.width)
                    .rotationEffect(sticker.angle)
                    .position(x: sticker.center.x * size.width, y: sticker.center.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

extension Artwork {
    /// A see-through picture in the size of the photo, to be laid over it.
    @MainActor func rendered(over photo: CGImage) -> CGImage? {
        guard !isEmpty else { return nil }
        let width: CGFloat = 400
        let size = CGSize(width: width, height: width * CGFloat(photo.height) / CGFloat(photo.width))
        let renderer = ImageRenderer(content: ArtworkLayer(art: self, size: size))
        renderer.scale = CGFloat(photo.width) / width
        renderer.isOpaque = false
        return renderer.cgImage
    }
}
