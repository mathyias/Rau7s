import AVFoundation
import CoreImage
import SwiftUI

/// Our own moving stickers. Each is drawn anew for every moment, on a square of a hundred by a hundred, and comes back
/// to where it began after `MovingSticker.loop` seconds.
struct MovingSticker: Identifiable {
    enum Theme: String, CaseIterable, Identifiable {
        case love, fun, mood, trendy
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .love: "Miłość"
            case .fun: "Śmieszne"
            case .mood: "Nastrój"
            case .trendy: "Trendy"
            }
        }
    }

    static let loop = 2.0
    static let rate = 20

    let id: String
    let theme: Theme
    /// What is drawn at a part 0...1 of the round.
    let draw: (inout StickerPen, Double) -> Void

    static func named(_ id: String) -> MovingSticker? { all.first { $0.id == id } }
}

/// Draws in hundredths of the sticker.
struct StickerPen {
    var ctx: GraphicsContext
    let k: Double

    func at(_ x: Double, _ y: Double, turn: Double = 0, scale: Double = 1, scaleX: Double = 1, opacity: Double = 1,
            _ body: (inout StickerPen) -> Void) {
        var inner = self
        inner.ctx.translateBy(x: x * k, y: y * k)
        inner.ctx.rotate(by: .degrees(turn))
        inner.ctx.scaleBy(x: scale * scaleX, y: scale)
        inner.ctx.opacity *= opacity
        body(&inner)
    }

    func fill(_ path: Path, _ color: Color) { ctx.fill(path.applying(.init(scaleX: k, y: k)), with: .color(color)) }

    func line(_ path: Path, _ color: Color, _ width: Double) {
        ctx.stroke(path.applying(.init(scaleX: k, y: k)), with: .color(color),
                   style: StrokeStyle(lineWidth: width * k, lineCap: .round, lineJoin: .round))
    }

    /// Cut out of paper: a white edge goes round it.
    func cut(_ path: Path, _ color: Color, edge: Double = 5) { line(path, .white, edge); fill(path, color) }

    func dot(_ x: Double, _ y: Double, _ r: Double, _ color: Color) {
        fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), color)
    }

    func emoji(_ sign: String, _ size: Double) { ctx.draw(Text(verbatim: sign).font(.system(size: size * k)), at: .zero) }

    func word(_ word: String, _ size: Double, _ color: Color, edge: Color = .white) {
        func text(_ ink: Color) -> Text {
            Text(verbatim: word).font(.system(size: size * k, weight: .black).width(.expanded)).foregroundStyle(ink)
        }
        let r = size * 0.075 * k
        for step in 0..<12 {
            let a = Double(step) * .pi / 6
            ctx.draw(text(edge), at: CGPoint(x: cos(a) * r, y: sin(a) * r))
        }
        ctx.draw(text(color), at: .zero)
    }

    /// Letters side by side, each with its own lift, turn and size.
    func letters(_ word: String, _ size: Double, step: Double, edge: Color = .white,
                 _ each: (Int) -> (color: Color, y: Double, turn: Double, scale: Double)) {
        let signs = Array(word)
        for (index, sign) in signs.enumerated() {
            let one = each(index)
            at((Double(index) - Double(signs.count - 1) / 2) * step, one.y, turn: one.turn, scale: one.scale) {
                $0.word(String(sign), size, one.color, edge: edge)
            }
        }
    }
}

private enum Figure {
    /// About twenty wide, its middle at zero.
    static let heart = Path { p in
        p.move(to: CGPoint(x: 0, y: 9))
        p.addCurve(to: CGPoint(x: -10, y: -3), control1: CGPoint(x: -4, y: 5.5), control2: CGPoint(x: -10, y: 2))
        p.addCurve(to: CGPoint(x: 0, y: -4.5), control1: CGPoint(x: -10, y: -10), control2: CGPoint(x: -2, y: -10))
        p.addCurve(to: CGPoint(x: 10, y: -3), control1: CGPoint(x: 2, y: -10), control2: CGPoint(x: 10, y: -10))
        p.addCurve(to: CGPoint(x: 0, y: 9), control1: CGPoint(x: 10, y: 2), control2: CGPoint(x: 4, y: 5.5))
        p.closeSubpath()
    }

    static func heart(_ size: Double) -> Path { heart.applying(.init(scaleX: size / 20, y: size / 20)) }

    static func star(_ points: Int, _ outer: Double, _ inner: Double) -> Path {
        Path { p in
            for step in 0..<points * 2 {
                let a = Double(step) * .pi / Double(points) - .pi / 2, r = step % 2 == 0 ? outer : inner
                let point = CGPoint(x: cos(a) * r, y: sin(a) * r)
                if step == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            p.closeSubpath()
        }
    }

    /// Four long rays, as light on glass.
    static func spark(_ r: Double) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: -r))
            for corner in [(r, 0.0), (0.0, r), (-r, 0.0), (0.0, -r)] {
                p.addQuadCurve(to: CGPoint(x: corner.0, y: corner.1), control: .zero)
            }
            p.closeSubpath()
        }
    }

    static func poly(_ points: [(Double, Double)], closed: Bool = true) -> Path {
        Path { p in
            for (index, point) in points.enumerated() {
                let point = CGPoint(x: point.0, y: point.1)
                if index == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            if closed { p.closeSubpath() }
        }
    }
}

private func wave(_ p: Double, _ times: Double = 1, _ shift: Double = 0) -> Double { sin((p * times + shift) * 2 * .pi) }
/// Up quickly, down slowly, `times` in a round.
private func beat(_ p: Double, _ times: Double) -> Double {
    let q = (p * times).truncatingRemainder(dividingBy: 1)
    return q < 0.18 ? q / 0.18 : max(0, 1 - (q - 0.18) / 0.5)
}
/// Comes in with a little too much and settles.
private func pop(_ p: Double, from start: Double, in length: Double = 0.16) -> Double {
    let q = min(1, max(0, (p - start) / length))
    return q == 0 ? 0 : 1 + 2.7 * pow(q - 1, 3) + 1.7 * pow(q - 1, 2)
}
private func part(_ p: Double, _ from: Double, _ to: Double) -> Double { min(1, max(0, (p - from) / (to - from))) }
private func smooth(_ q: Double) -> Double { q * q * (3 - 2 * q) }

private let red = Color(red: 0.96, green: 0.16, blue: 0.29), pink = Color(red: 1, green: 0.42, blue: 0.65)
private let orange = Color(red: 1, green: 0.42, blue: 0.13), yellow = Color(red: 1, green: 0.82, blue: 0.12)
private let blue = Color(red: 0.17, green: 0.53, blue: 1), green = Color(red: 0.2, green: 0.78, blue: 0.47)
private let violet = Color(red: 0.55, green: 0.33, blue: 0.96), night = Color(red: 0.09, green: 0.09, blue: 0.12)
private let party = [red, yellow, blue, green, violet, orange]

extension MovingSticker {
    static let all: [MovingSticker] = loves + funny + moods + trends

    private static let loves = [
        MovingSticker(id: "heartbeat", theme: .love) { pen, p in
            let on = beat(p, 2)
            pen.at(50, 50) { $0.line(Figure.heart(62 + 30 * (1 - on)), pink.opacity(on * 0.7), 2.5) }
            pen.at(50, 50, scale: 0.9 + 0.16 * on) {
                $0.cut(Figure.heart(62), red)
                $0.at(-14, -11, turn: -35) { $0.fill(Path(ellipseIn: CGRect(x: -7, y: -4, width: 14, height: 8)), .white.opacity(0.55)) }
            }
        },
        MovingSticker(id: "hearts", theme: .love) { pen, p in
            for index in 0..<7 {
                let q = (p + Double(index) / 7).truncatingRemainder(dividingBy: 1)
                let x = 50 + Double(index % 3 - 1) * 20 + wave(q, 1.5, Double(index) * 0.3) * 8
                pen.at(x, 94 - q * 84, turn: wave(q, 1, Double(index) * 0.2) * 16, scale: min(1, q * 6), opacity: min(1, (1 - q) * 3)) {
                    $0.cut(Figure.heart(17 + Double(index % 3) * 6), [red, pink, violet][index % 3], edge: 3)
                }
            }
        },
        MovingSticker(id: "arrow", theme: .love) { pen, p in
            let hit = smooth(part(p, 0.08, 0.26)), off = part(p, 0.88, 1), shake = p > 0.26 && p < 0.5 ? wave(p, 14) * (0.5 - p) * 26 : 0
            let x = -70 + 120 * hit
            func half(_ pen: StickerPen, _ from: Double, _ to: Double) {
                pen.line(Figure.poly([(from, 0), (to, 0)], closed: false), .white, 7)
                pen.line(Figure.poly([(from, 0), (to, 0)], closed: false), night, 3.4)
            }
            pen.at(x, 52, turn: -18, opacity: 1 - off) { pen in
                half(pen, -46, 0)
                for back in [-44.0, -38, -32] { pen.line(Figure.poly([(back - 5, -7), (back, 0), (back - 5, 7)], closed: false), yellow, 3) }
            }
            pen.at(50, 50, turn: shake) { $0.cut(Figure.heart(58), red) }
            pen.at(x, 52, turn: -18, opacity: 1 - off) { pen in
                guard hit > 0.6 else { return }
                half(pen, 14, 42)
                pen.cut(Figure.poly([(52, 0), (39, -7), (39, 7)]), yellow, edge: 3)
            }
        },
        MovingSticker(id: "love", theme: .love) { pen, p in
            pen.at(50, 50) {
                $0.letters("LOVE", 25, step: 23) { index in
                    let on = beat((p + 1 - Double(index) * 0.09).truncatingRemainder(dividingBy: 1), 1)
                    return ([red, pink, orange, violet][index], -14 * on, wave(p, 1, Double(index) * 0.25) * 6, 1 + 0.12 * on)
                }
            }
        },
        MovingSticker(id: "kiss", theme: .love) { pen, p in
            for (index, spot) in [(33.0, 36.0, -18.0), (67, 48, 14), (42, 72, -4)].enumerated() {
                let start = Double(index) * 0.2 + 0.03
                pen.at(spot.0, spot.1, turn: spot.2, scale: 2 - pop(p, from: start), opacity: part(p, start, start + 0.06) * (1 - part(p, 0.88, 0.98))) {
                    $0.emoji("💋", 36)
                }
            }
        },
        MovingSticker(id: "mended", theme: .love) { pen, p in
            // Two halves that find each other.
            let apart = p < 0.45 ? 1 - smooth(part(p, 0.1, 0.45)) : smooth(part(p, 0.9, 1)), on = p > 0.45 ? beat(part(p, 0.45, 0.9), 2) : 0
            let crack = [(0.0, -60.0), (0, -15), (5, -8), (-5, 2), (4, 11), (0, 18), (0, 60)]
            for side in [-1.0, 1] {
                pen.at(50 + side * 13 * apart, 50, turn: side * 12 * apart, scale: 1 + 0.12 * on) { pen in
                    pen.ctx.clip(to: Figure.poly(crack + [(side * 70, 60), (side * 70, -60)]).applying(.init(scaleX: pen.k, y: pen.k)))
                    pen.cut(Figure.heart(58), side < 0 ? red : pink)
                }
            }
        },
    ]

    private static let funny = [
        MovingSticker(id: "haha", theme: .fun) { pen, p in
            pen.at(50, 50, turn: -6) {
                $0.letters("HAHA", 24, step: 23) { index in
                    ([yellow, orange, yellow, orange][index], abs(wave(p, 4, Double(index) * 0.12)) * -13, wave(p, 4, Double(index) * 0.2) * 9, 1)
                }
            }
        },
        MovingSticker(id: "eyes", theme: .fun) { pen, p in
            // They look left, right, and then at you.
            let look = p < 0.3 ? -1.0 : p < 0.36 ? -1 + 2 * part(p, 0.3, 0.36) : p < 0.62 ? 1 : p < 0.68 ? 1 - part(p, 0.62, 0.68) : p > 0.95 ? -part(p, 0.95, 1) : 0
            let shut = max(0, 1 - abs(p - 0.8) / 0.045)
            for x in [29.0, 71] {
                pen.at(x, 50, scale: 1) { pen in
                    let open = Path(ellipseIn: CGRect(x: -19, y: -25 * (1 - shut * 0.94), width: 38, height: 50 * (1 - shut * 0.94)))
                    pen.line(open, night, 6)
                    pen.fill(open, .white)
                    pen.ctx.clip(to: open.applying(.init(scaleX: pen.k, y: pen.k)))
                    pen.dot(look * 8, 4, 10, night)
                    pen.dot(look * 8 + 3, 0, 3, .white)
                }
            }
        },
        MovingSticker(id: "shades", theme: .fun) { pen, p in
            // The glasses come down and everything is fine.
            let down = smooth(part(p, 0.12, 0.42)), up = smooth(part(p, 0.92, 1))
            pen.at(50, 56) { $0.emoji(p < 0.42 || p > 0.95 ? "😐" : "😏", 66) }
            pen.at(50, -18 + 67 * (down - up), turn: (1 - down) * -25) { pen in
                let glass = Figure.poly([(-30, -6), (30, -6), (30, -1), (26, -1), (22, 9), (8, 9), (4, -1), (-4, -1), (-8, 9), (-22, 9), (-26, -1), (-30, -1)])
                pen.cut(glass, .black, edge: 2.5)
                let shine = part(p, 0.45, 0.65)
                pen.ctx.clip(to: glass.applying(.init(scaleX: pen.k, y: pen.k)))
                pen.at(-40 + shine * 80, 0, turn: 22) { $0.fill(Path(CGRect(x: -3, y: -20, width: 6, height: 40)), .white.opacity(0.8)) }
            }
        },
        MovingSticker(id: "omg", theme: .fun) { pen, p in
            let on = beat(p, 2)
            pen.at(50, 50, turn: p * 30, scale: 0.92 + 0.08 * on) { $0.cut(Figure.star(12, 46, 34), blue, edge: 4) }
            pen.at(50, 50, turn: -8, scale: 0.85 + 0.2 * on) { $0.word("OMG", 21, .white, edge: night) }
        },
        MovingSticker(id: "ghost", theme: .fun) { pen, p in
            pen.at(50 + wave(p) * 10, 48 + wave(p, 2) * 6, turn: wave(p) * 7) { pen in
                let body = Path { b in
                    b.move(to: CGPoint(x: -25, y: 32))
                    b.addLine(to: CGPoint(x: -25, y: -8))
                    b.addArc(center: CGPoint(x: 0, y: -8), radius: 25, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    b.addLine(to: CGPoint(x: 25, y: 32))
                    for step in 0..<5 {
                        let x = 25 - Double(step + 1) * 10
                        b.addQuadCurve(to: CGPoint(x: x, y: 32), control: CGPoint(x: x + 5, y: 32 + (step % 2 == 0 ? -1 : 1) * (9 + wave(p, 2) * 4)))
                    }
                    b.closeSubpath()
                }
                pen.line(body, night, 4)
                pen.fill(body, .white)
                pen.dot(-9, -9, 4, night); pen.dot(9, -9, 4, night)
                pen.fill(Path(ellipseIn: CGRect(x: -5, y: 1, width: 10, height: 8 + wave(p, 2) * 4)), night)
                pen.dot(-17, 0, 4, pink.opacity(0.6)); pen.dot(17, 0, 4, pink.opacity(0.6))
            }
        },
        MovingSticker(id: "rolling", theme: .fun) { pen, p in
            let x = wave(p, 1, -0.25)
            pen.at(50 + x * 24, 58, turn: x * 95) { $0.emoji("🤣", 50) }
            for index in 0..<3 {
                let q = (p * 3 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                pen.at(28 + Double(index) * 22, 26 - q * 14, turn: Double(index - 1) * 14, scale: 0.7 + q * 0.4, opacity: 1 - q) { $0.word("HA", 11, yellow, edge: night) }
            }
        },
        MovingSticker(id: "dance", theme: .fun) { pen, p in
            let hop = abs(wave(p, 2))
            pen.fill(Path(ellipseIn: CGRect(x: 30 + hop * 5, y: 86, width: 40 - hop * 10, height: 7)), .black.opacity(0.28))
            pen.at(50, 52 - hop * 12, turn: wave(p, 2) * 13, scale: 1 - (1 - hop) * 0.05, scaleX: p < 0.5 ? 1 : -1) { $0.emoji("🕺", 66) }
        },
        MovingSticker(id: "what", theme: .fun) { pen, p in
            pen.at(50, 57) { $0.emoji("🤨", 56) }
            for (index, spot) in [(18.0, 32.0, -20.0), (50, 15, 0), (82, 32, 20)].enumerated() {
                let start = 0.08 + Double(index) * 0.16
                pen.at(spot.0, spot.1, turn: spot.2 + wave(p, 3) * 6, scale: pop(p, from: start) * (1 - part(p, 0.9, 1))) { $0.word("?", 26, [red, blue, violet][index]) }
            }
        },
    ]

    private static let moods = [
        MovingSticker(id: "fire", theme: .mood) { pen, p in
            func flame(_ pen: StickerPen, _ size: Double, _ color: Color, _ shift: Double, edge: Bool) {
                let sway = wave(p, 2, shift) * 5, tall = 1 + wave(p, 3, shift) * 0.06
                let path = Path { f in
                    f.move(to: CGPoint(x: 0, y: 30))
                    f.addCurve(to: CGPoint(x: -16, y: -6), control1: CGPoint(x: -27, y: 30), control2: CGPoint(x: -29, y: 8))
                    f.addCurve(to: CGPoint(x: sway, y: -44 * tall), control1: CGPoint(x: -4, y: -14), control2: CGPoint(x: -9 + sway, y: -30))
                    f.addCurve(to: CGPoint(x: 15, y: -8), control1: CGPoint(x: 3 + sway, y: -28), control2: CGPoint(x: 19, y: -24))
                    f.addCurve(to: CGPoint(x: 0, y: 30), control1: CGPoint(x: 31, y: 7), control2: CGPoint(x: 26, y: 30))
                    f.closeSubpath()
                }.applying(.init(scaleX: size, y: size))
                if edge { pen.cut(path, color) } else { pen.fill(path, color) }
            }
            pen.at(50, 58) { flame($0, 1.05, red, 0, edge: true) }
            pen.at(50, 66) { flame($0, 0.74, orange, 0.2, edge: false) }
            pen.at(50, 74) { flame($0, 0.44, yellow, 0.45, edge: false) }
        },
        MovingSticker(id: "confetti", theme: .mood) { pen, p in
            pen.at(24, 80, turn: wave(p, 4) * 4, scale: 1 + beat(p, 1) * 0.12) { $0.emoji("🎉", 34) }
            for index in 0..<26 {
                let seed = Double(index), away = part(p, 0.04, 0.9), speed: Double = 48 + (seed * 37).truncatingRemainder(dividingBy: 46)
                let a: Double = (-85 + (seed * 53).truncatingRemainder(dividingBy: 80)) * Double.pi / 180, q: Double = 1 - pow(1 - away, 2.4)
                let x: Double = 28 + cos(a) * speed * q, y: Double = 74 + sin(a) * speed * q + away * away * 26
                pen.at(x, y, turn: seed * 40 + p * 720, scaleX: wave(p, 3, seed * 0.13),
                       opacity: min(1, away * 12) * min(1, (1 - away) * 4)) {
                    $0.fill(Path(CGRect(x: -2.6, y: -1.6, width: 5.2, height: 3.2)), party[index % party.count])
                }
            }
        },
        MovingSticker(id: "stars", theme: .mood) { pen, p in
            for (index, spot) in [(50.0, 50.0, 30.0), (22, 26, 16), (78, 24, 13), (80, 74, 18), (22, 78, 12)].enumerated() {
                let on = 0.5 + 0.5 * wave(p, 2, Double(index) * 0.21)
                pen.at(spot.0, spot.1, turn: on * 14, scale: 0.35 + 0.65 * on) { $0.cut(Figure.spark(spot.2), index % 2 == 0 ? yellow : .white, edge: 2) }
            }
        },
        MovingSticker(id: "wow", theme: .mood) { pen, p in
            pen.at(50, 50, turn: -7) {
                $0.letters("WOW", 32, step: 30, edge: night) { index in
                    let on = pop(p, from: 0.04 + Double(index) * 0.12) * (1 - part(p, 0.92, 1))
                    return ([yellow, pink, yellow][index], wave(p, 2, Double(index) * 0.2) * 3, 0, on * (1 + 0.05 * wave(p, 4)))
                }
            }
        },
        MovingSticker(id: "sun", theme: .mood) { pen, p in
            for ray in 0..<12 {
                pen.at(50, 50, turn: Double(ray) * 30 + p * 30) {
                    let reach = 40 + wave(p, 2, Double(ray % 2) * 0.5) * 4
                    $0.cut(Figure.poly([(-5, -27), (5, -27), (0, -reach)]), orange, edge: 3)
                }
            }
            pen.dot(50, 50, 25, .white); pen.dot(50, 50, 22.5, yellow)
            pen.at(50, 50) { pen in
                pen.dot(-8, -3, 2.6, night); pen.dot(8, -3, 2.6, night)
                pen.line(Path { $0.addArc(center: CGPoint(x: 0, y: 2), radius: 9, startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false) }, night, 2.4)
                pen.dot(-14, 4, 3, orange.opacity(0.6)); pen.dot(14, 4, 3, orange.opacity(0.6))
            }
        },
        MovingSticker(id: "notes", theme: .mood) { pen, p in
            for index in 0..<4 {
                let q = (p + Double(index) / 4).truncatingRemainder(dividingBy: 1)
                let x: Double = 22 + q * 58, y: Double = 78 - q * 52 + wave(q, 1.5) * 11
                pen.at(x, y, turn: wave(q, 2) * 18, scale: 0.6 + 0.4 * wave(q, 0.5), opacity: min(1, q * 6) * min(1, (1 - q) * 6)) {
                    $0.word(index % 2 == 0 ? "♪" : "♫", 34, [violet, pink, blue, orange][index])
                }
            }
        },
    ]

    private static let trends = [
        MovingSticker(id: "trendy", theme: .trendy) { pen, p in
            pen.at(50, 50) {
                $0.letters("TRENDY", 17, step: 15.4, edge: night) { index in
                    let on = beat((p + 1 - Double(index) * 0.07).truncatingRemainder(dividingBy: 1), 1)
                    return (on > 0.35 ? Color.brand : Color.white, -12 * on, 0, 1 + 0.18 * on)
                }
            }
        },
        MovingSticker(id: "rise", theme: .trendy) { pen, p in
            // The line of a trend goes up and its end shoots off.
            pen.cut(Path(roundedRect: CGRect(x: 10, y: 16, width: 80, height: 68), cornerRadius: 16), night, edge: 4)
            let points = [(20.0, 72.0), (36, 58), (48, 64), (62, 42), (78, 28)], drawn = smooth(part(p, 0.05, 0.55)) * 4
            var seen = [points[0]]
            for index in 0..<4 where drawn > Double(index) {
                let q = min(1, drawn - Double(index)), a = points[index], b = points[index + 1]
                seen.append((a.0 + (b.0 - a.0) * q, a.1 + (b.1 - a.1) * q))
            }
            let end = seen[seen.count - 1], on = p > 0.55 ? beat(part(p, 0.55, 1), 2) : 0
            pen.ctx.opacity = 1 - part(p, 0.94, 1)
            pen.line(Figure.poly(seen, closed: false), .brand, 6)
            pen.dot(end.0, end.1, 6 + on * 6, Color.brand.opacity(0.4)); pen.dot(end.0, end.1, 5.5, .white)
        },
        MovingSticker(id: "first", theme: .trendy) { pen, p in
            pen.at(50, 50, turn: p * 36) { $0.cut(Figure.star(10, 45, 37), yellow, edge: 4) }
            pen.at(50, 50, turn: -8, scale: 0.95 + 0.14 * beat(p, 2)) { $0.word("#1", 32, night) }
        },
        MovingSticker(id: "sign", theme: .trendy) { pen, p in
            // Our letter turns round like a coin.
            let side = cos(p * 2 * .pi)
            pen.at(50, 50, scaleX: max(0.06, abs(side))) { pen in
                pen.dot(0, 0, 41, .white); pen.dot(0, 0, 37, .brand)
                pen.at(0, 1, scaleX: 1) { $0.word("T", 44, .white, edge: .clear) }
            }
        },
    ]
}

/// A moving sticker at one moment.
struct MovingFace: View {
    let id: String
    let time: Double
    let side: CGFloat

    var body: some View {
        Canvas { ctx, size in
            guard let sticker = MovingSticker.named(id) else { return }
            var pen = StickerPen(ctx: ctx, k: size.width / 100)
            sticker.draw(&pen, time.truncatingRemainder(dividingBy: MovingSticker.loop) / MovingSticker.loop)
        }
        .frame(width: side, height: side)
    }
}

/// It moves by itself, for as long as it is seen.
struct LiveMovingFace: View {
    let id: String
    let side: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / Double(MovingSticker.rate), paused: reduceMotion)) { moment in
            MovingFace(id: id, time: reduceMotion ? MovingSticker.pose : moment.date.timeIntervalSinceReferenceDate, side: side)
        }
    }
}

extension MovingSticker {
    /// The moment at which every one of them shows what it is.
    static let pose = 1.3
}

/// One moving sticker as the pictures of its round, for the film.
struct MovingSprite: Sendable {
    let frames: [CGImage]
    /// Its middle and its width in parts of the picture.
    let center: CGPoint
    let width: CGFloat

    @MainActor static func make(_ art: Artwork) async -> [MovingSprite] {
        let moving = art.stickers.filter(\.moves)
        // All of them together have to stay light.
        let finest = 460 / max(1, sqrt(CGFloat(moving.count) / 2))
        var made: [MovingSprite] = []
        for sticker in moving {
            guard case .moving(let id) = sticker.content else { continue }
            let width = StickerFace.moving * sticker.scale
            // Turned it needs more room than it has standing straight.
            let room = CGFloat(abs(cos(sticker.angle.radians)) + abs(sin(sticker.angle.radians)))
            var frames: [CGImage] = []
            for index in 0..<Int(loop) * rate {
                let face = MovingFace(id: id, time: Double(index) / Double(rate), side: 100)
                    .rotationEffect(sticker.angle).frame(width: 100 * room, height: 100 * room)
                let renderer = ImageRenderer(content: face)
                renderer.scale = min(finest, width * room * 1080) / (100 * room)
                renderer.isOpaque = false
                if let image = renderer.cgImage { frames.append(image) }
                await Task.yield()
            }
            if !frames.isEmpty { made.append(MovingSprite(frames: frames, center: sticker.center, width: width * room)) }
        }
        return made
    }

    private static let loop = MovingSticker.loop
    private static let rate = MovingSticker.rate

    func lay(over image: CIImage, at time: Double) -> CIImage {
        let extent = image.extent
        let frame = CIImage(cgImage: frames[Int(((time + MovingSticker.pose) * Double(Self.rate)).rounded()) % frames.count])
        let scale = width * extent.width / frame.extent.width
        return frame.transformed(by: CGAffineTransform(translationX: -frame.extent.midX, y: -frame.extent.midY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: extent.minX + center.x * extent.width, y: extent.maxY - center.y * extent.height))
            .composited(over: image).cropped(to: extent)
    }
}

/// A photo that stands still for as long as a film takes: something moving is then laid on it.
enum StillFilm {
    static func make(_ photo: CGImage, length: Double, rate: Int = MovingSticker.rate) async throws -> FilmFile {
        try await Task.detached(priority: .userInitiated) {
            let url = FilmFile.newURL()
            do {
                let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
                let video = AVAssetWriterInput(mediaType: .video, outputSettings: VideoFormat.master.settings)
                video.expectsMediaDataInRealTime = false
                let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
                guard writer.canAdd(video) else { throw LibraryError.incomplete }
                writer.add(video)
                guard writer.startWriting() else { throw writer.error ?? LibraryError.incomplete }
                writer.startSession(atSourceTime: .zero)
                let image = CIImage(cgImage: photo)
                guard let frame = FramePool(.master).draw(image, crop: image.extent, with: CIContext()) else { throw LibraryError.incomplete }
                let count = max(1, Int((length * Double(rate)).rounded()))
                for index in 0..<count {
                    while !video.isReadyForMoreMediaData {
                        guard writer.status == .writing else { throw writer.error ?? LibraryError.incomplete }
                        try await Task.sleep(for: .milliseconds(4))
                    }
                    guard adaptor.append(frame, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(rate))) else {
                        throw writer.error ?? LibraryError.incomplete
                    }
                }
                video.markAsFinished()
                writer.endSession(atSourceTime: CMTime(value: CMTimeValue(count), timescale: CMTimeScale(rate)))
                await writer.finishWriting()
                guard writer.status == .completed else { throw writer.error ?? LibraryError.incomplete }
                return FilmFile(url: url, length: length, sound: false)
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        }.value
    }
}
