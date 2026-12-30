import AVFoundation
import CoreImage
import SwiftUI

/// Our own moving stickers. Each is drawn anew for every moment, on a square of a hundred by a hundred, and comes back
/// to where it began after `MovingSticker.loop` seconds.
struct MovingSticker: Identifiable {
    enum Theme: String, CaseIterable, Identifiable {
        case trendy, words, love, fun, mood, party, animals, food, travel, sport
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .love: "Miłość"
            case .fun: "Śmieszne"
            case .mood: "Nastrój"
            case .trendy: "Trendy"
            case .words: "Słowa"
            case .party: "Impreza"
            case .animals: "Zwierzaki"
            case .food: "Jedzenie"
            case .travel: "Podróże"
            case .sport: "Sport"
            }
        }
    }

    static let loop = 2.0
    static let rate = 20

    let id: String
    let theme: Theme
    /// What is drawn at a part 0...1 of the round.
    let draw: (inout StickerPen, Double) -> Void

    static func named(_ id: String) -> MovingSticker? { known[id] }
    private static let known = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { one, _ in one })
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
    static let all: [MovingSticker] = {
        let first = loves + moreLoves + funny + moreFunny, second = moods + moreMoods + trends + words
        return first + second + parties + animals + foods + travels + sports
    }()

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
    /// On the shelf there are many of them at once, so they move less often, and not at all while it is scrolled.
    var rate = Double(MovingSticker.rate)
    var resting = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / rate, paused: reduceMotion || resting)) { moment in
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

/// The ways in which a sign can move; every one of them ends where it began.
private enum Motion {
    case bounce, swing, spin, pulse, shake, float, flip, roll, jump, pop, nod

    func move(_ pen: StickerPen, _ p: Double, x: Double = 50, y: Double = 50, _ body: (inout StickerPen) -> Void) {
        switch self {
        case .bounce:
            let up = abs(wave(p, 2))
            pen.fill(Path(ellipseIn: CGRect(x: x - 16 + up * 5, y: y + 33, width: 32 - up * 10, height: 6)), .black.opacity(0.25))
            pen.at(x, y + 4 - up * 17, scale: 0.95 + up * 0.05, body)
        case .swing: pen.at(x, y, turn: wave(p, 2) * 15, body)
        case .spin: pen.at(x, y, turn: p * 360, body)
        case .pulse: pen.at(x, y, scale: 0.88 + 0.18 * beat(p, 2), body)
        case .shake:
            let on = p < 0.55 ? sin(part(p, 0, 0.55) * .pi) : 0
            pen.at(x + wave(p, 16) * 4 * on, y, turn: wave(p, 12) * 9 * on, body)
        case .float: pen.at(x + wave(p) * 7, y + wave(p, 2) * 6, turn: wave(p) * 7, body)
        case .flip:
            let side = cos(p * 2 * .pi)
            pen.at(x, y, scaleX: abs(side) < 0.06 ? 0.06 : side, body)
        case .roll:
            let way = wave(p, 1, -0.25)
            pen.at(x + way * 22, y + 4, turn: way * 110, body)
        case .jump:
            let on = sin(part(p, 0.1, 0.5) * .pi), again = sin(part(p, 0.5, 0.75) * .pi)
            pen.at(x, y + 8 - on * 24 - again * 9, turn: smooth(part(p, 0.1, 0.5)) * 360, body)
        case .pop: pen.at(x, y, turn: wave(p, 2) * 4, scale: max(0.01, settled(p, 0.02) * (1 - part(p, 0.9, 1))), body)
        case .nod: pen.at(x, y + abs(wave(p, 2)) * 6, turn: wave(p, 1) * 5, scale: 1 + wave(p, 2) * 0.03, body)
        }
    }
}

/// `pop` under another name, for where `pop` is a motion.
private func settled(_ p: Double, _ start: Double) -> Double { pop(p, from: start) }

extension MovingSticker {
    /// An emoji that moves, with something small that flies off it.
    private static func sign(_ id: String, _ theme: Theme, _ sign: String, _ motion: Motion, size: Double = 60, off: String? = nil) -> MovingSticker {
        MovingSticker(id: id, theme: theme) { pen, p in
            motion.move(pen, p) { $0.emoji(sign, size) }
            guard let off else { return }
            for index in 0..<3 {
                let q = (p + Double(index) / 3).truncatingRemainder(dividingBy: 1), side = Double(index - 1)
                pen.at(50 + side * (20 + q * 16), 34 - q * 24, turn: side * 18 + wave(q) * 10, scale: 0.5 + q * 0.5,
                       opacity: min(1, q * 5) * min(1, (1 - q) * 3)) { $0.emoji(off, 17) }
            }
        }
    }

    private enum Say { case hop, wave, drop, plate, burst, stamp, neon }

    /// A word of ours. Long ones get smaller letters.
    private static func say(_ id: String, _ word: String, _ way: Say, _ colours: [Color]) -> MovingSticker {
        let count = Double(word.count), step = min(27, 92 / count), size = step * 1.12
        return MovingSticker(id: id, theme: .words) { pen, p in
            func colour(_ index: Int) -> Color { colours[index % colours.count] }
            switch way {
            case .hop:
                pen.at(50, 52, turn: -5) {
                    $0.letters(word, size, step: step) { index in
                        let on = beat((p + 1 - Double(index) * 0.07).truncatingRemainder(dividingBy: 1), 1)
                        return (colour(index), -15 * on, on * 8, 1 + 0.1 * on)
                    }
                }
            case .wave:
                pen.at(50, 50) {
                    $0.letters(word, size, step: step, edge: night) { index in
                        (colour(index), wave(p, 2, Double(index) * -0.12) * 7, wave(p, 2, Double(index) * -0.12 + 0.25) * 9, 1)
                    }
                }
            case .drop:
                pen.at(50, 50, turn: 4, opacity: 1 - part(p, 0.92, 1)) {
                    $0.letters(word, size, step: step) { index in
                        let start = 0.03 + Double(index) * 0.05, fall = pop(p, from: start, in: 0.2)
                        return (colour(index), -70 * (1 - fall), (1 - fall) * 40, max(0.01, min(1, part(p, start, start + 0.05))))
                    }
                }
            case .plate:
                let on = 0.94 + 0.09 * beat(p, 2)
                pen.at(50, 50, turn: -7 + wave(p) * 4, scale: on) {
                    $0.cut(Path(roundedRect: CGRect(x: -47, y: -size * 0.78, width: 94, height: size * 1.56), cornerRadius: size * 0.42), colour(0))
                    $0.letters(word, size * 0.86, step: step * 0.88, edge: .clear) { _ in (.white, 0, 0, 1) }
                }
            case .burst:
                pen.at(50, 50, turn: p * 30) { $0.cut(Figure.star(12, 46, 35), colour(0), edge: 4) }
                pen.at(50, 50, turn: -8, scale: 0.78 + 0.13 * beat(p, 2)) { $0.letters(word, size, step: step, edge: night) { _ in (.white, 0, 0, 1) } }
            case .stamp:
                let down = part(p, 0.05, 0.16), away = part(p, 0.92, 1)
                pen.at(50, 50, turn: -12, scale: 2.2 - 1.2 * smooth(down), opacity: down * (1 - away)) {
                    let frame = Path(roundedRect: CGRect(x: -46, y: -size * 0.8, width: 92, height: size * 1.6), cornerRadius: 5)
                    $0.cut(frame, .white, edge: 7)
                    $0.line(frame, colour(0), 3)
                    $0.letters(word, size * 0.84, step: step * 0.86, edge: .clear) { _ in (colour(0), 0, 0, 1) }
                }
            case .neon:
                let step12 = Int(p * 20), on = [3, 4, 7].contains(step12) ? 0.35 : 1.0
                pen.at(50, 50) {
                    $0.fill(Path(roundedRect: CGRect(x: -49, y: -size * 0.85, width: 98, height: size * 1.7), cornerRadius: 12), night)
                    $0.letters(word, size * 0.9, step: step * 0.92, edge: colour(0).opacity(0.75 * on)) { _ in (.white.opacity(0.35 + 0.65 * on), 0, 0, 1) }
                }
            }
        }
    }

    private static let words = [
        say("lol", "LOL", .hop, [yellow, orange, red]), say("yes", "YES", .burst, [green]), say("nope", "NOPE", .stamp, [red]),
        say("cool", "COOL", .wave, [blue, .white]), say("hello", "HELLO", .hop, [pink, violet, blue, green, orange]), say("bye", "BYE", .drop, [violet, pink, blue]),
        say("wait", "WAIT", .plate, [orange]), say("slay", "SLAY", .neon, [pink]), say("vibes", "VIBES", .wave, [pink, yellow, blue]),
        say("mood-word", "MOOD", .plate, [violet]), say("sorry", "SORRY", .drop, [blue]), say("thx", "THX", .burst, [pink]),
        say("noway", "NO WAY", .stamp, [blue]), say("live", "TONIGHT", .neon, [blue]),
    ]

    private static let moreLoves = [
        sign("inlove", .love, "😍", .pulse, off: "❤️"), sign("blow", .love, "😘", .nod, off: "💋"), sign("rose", .love, "🌹", .swing), sign("letter", .love, "💌", .float, off: "💗"),
        sign("hug", .love, "🤗", .swing, off: "💛"), sign("teddy", .love, "🧸", .bounce, off: "❤️"), sign("ring", .love, "💍", .pop, off: "✨"),
        MovingSticker(id: "orbit", theme: .love) { pen, p in
            for index in 0..<6 {
                let a = (p + Double(index) / 6) * 2 * .pi, near = sin(a)
                guard near < 0 else { continue }
                pen.at(50 + cos(a) * 38, 50 + near * 12, scale: 0.75 + near * 0.2) { $0.cut(Figure.heart(17), [pink, violet, yellow][index % 3], edge: 3) }
            }
            pen.at(50, 50, scale: 0.94 + 0.08 * beat(p, 2)) { $0.cut(Figure.heart(46), red) }
            for index in 0..<6 {
                let a = (p + Double(index) / 6) * 2 * .pi, near = sin(a)
                guard near >= 0 else { continue }
                pen.at(50 + cos(a) * 38, 50 + near * 12, scale: 0.75 + near * 0.2) { $0.cut(Figure.heart(17), [pink, violet, yellow][index % 3], edge: 3) }
            }
        },
    ]

    private static let moreFunny = [
        sign("skull", .fun, "💀", .shake), sign("clown", .fun, "🤡", .swing, off: "🎈"), sign("mindblown", .fun, "🤯", .pulse, off: "💥"), sign("alien", .fun, "👽", .float, off: "🛸"),
        sign("robot", .fun, "🤖", .nod), sign("poop", .fun, "💩", .bounce, off: "🪰"), sign("crazy", .fun, "🤪", .jump), sign("upside", .fun, "🙃", .flip),
        MovingSticker(id: "facepalm", theme: .fun) { pen, p in
            // The hand comes from the side and covers it all.
            let on = smooth(part(p, 0.15, 0.3)) - smooth(part(p, 0.85, 1))
            pen.at(50, 54 + on * 3) { $0.emoji(p < 0.24 || p > 0.93 ? "😐" : "😑", 62) }
            pen.at(104 - on * 50, 50, turn: 30 - on * 24) { $0.emoji("✋", 52) }
        },
        MovingSticker(id: "typing", theme: .fun) { pen, p in
            pen.at(50, 48) { pen in
                let bubble = Path { b in
                    b.addRoundedRect(in: CGRect(x: -42, y: -26, width: 84, height: 48), cornerSize: CGSize(width: 24, height: 24))
                    b.addPath(Figure.poly([(-28, 14), (-34, 36), (-10, 20)]))
                }
                pen.cut(bubble, blue)
                for index in 0..<3 {
                    let on = max(0, wave(p, 2, -Double(index) * 0.13))
                    pen.dot(Double(index - 1) * 20, -2 - on * 9, 6.5, .white.opacity(0.6 + 0.4 * on))
                }
            }
        },
    ]

    private static let moreMoods = [
        sign("sleepy", .mood, "😴", .nod, off: "💤"), sign("crying", .mood, "😭", .shake, off: "💧"), sign("angry", .mood, "😡", .shake, off: "💢"),
        sign("chill", .mood, "😌", .float, off: "✨"), sign("freezing", .mood, "🥶", .shake, off: "❄️"),
        MovingSticker(id: "battery", theme: .mood) { pen, p in
            // It fills up and is empty again.
            let full = smooth(part(p, 0.1, 0.8)) * (1 - part(p, 0.93, 1))
            pen.at(48, 50) { pen in
                pen.cut(Path(roundedRect: CGRect(x: -38, y: -21, width: 76, height: 42), cornerRadius: 10), night)
                pen.cut(Path(roundedRect: CGRect(x: 40, y: -8, width: 6, height: 16), cornerRadius: 3), night, edge: 3)
                pen.fill(Path(roundedRect: CGRect(x: -33, y: -16, width: max(6, 66 * full), height: 32), cornerRadius: 6), full < 0.3 ? red : full < 0.65 ? yellow : green)
                pen.at(0, 0) { $0.emoji("⚡️", 22) }
            }
        },
    ]

    private static let parties = [
        sign("disco", .party, "🪩", .swing, off: "✨"), sign("cheers", .party, "🥂", .pulse, off: "✨"), sign("cake", .party, "🎂", .bounce, off: "🎉"), sign("gift", .party, "🎁", .shake, off: "⭐️"),
        sign("dj", .party, "🎧", .nod, off: "🎵"), sign("dancer", .party, "💃", .swing, off: "🎶"),
        MovingSticker(id: "balloons", theme: .party) { pen, p in
            for (index, spot) in [(28.0, 46.0), (72, 44), (50, 32)].enumerated() {
                let x = spot.0 + wave(p, 1, Double(index) * 0.3) * 4, y = spot.1 + wave(p, 2, Double(index) * 0.3) * 4
                pen.line(Path { s in
                    s.move(to: CGPoint(x: x, y: y + 20))
                    s.addQuadCurve(to: CGPoint(x: 50, y: 94), control: CGPoint(x: x + wave(p, 1, 0.2) * 8, y: 74))
                }, .white, 1.6)
                pen.at(x, y, turn: wave(p, 1, Double(index) * 0.3) * 6) {
                    $0.cut(Figure.poly([(-4, 23), (4, 23), (0, 17)]), [red, blue, yellow][index], edge: 3)
                    $0.cut(Path(ellipseIn: CGRect(x: -16, y: -20, width: 32, height: 39)), [red, blue, yellow][index], edge: 3)
                    $0.at(-6, -9, turn: 25) { $0.fill(Path(ellipseIn: CGRect(x: -3, y: -5, width: 6, height: 10)), .white.opacity(0.6)) }
                }
            }
        },
        MovingSticker(id: "fireworks", theme: .party) { pen, p in
            for (index, spot) in [(50.0, 44.0), (24, 66), (76, 68)].enumerated() {
                let q = (p + Double(index) / 3).truncatingRemainder(dividingBy: 1), out = 1 - pow(1 - min(1, q * 1.5), 3), reach = index == 0 ? 36.0 : 22.0
                for ray in 0..<12 {
                    pen.at(spot.0, spot.1 + q * q * 8, turn: Double(ray) * 30, opacity: 1 - part(q, 0.55, 0.95)) {
                        $0.line(Figure.poly([(0, -reach * out * (0.35 + q * 0.6)), (0, -reach * out)], closed: false), party[(index * 2 + ray % 2) % party.count], 3.4)
                    }
                }
            }
        },
    ]

    private static let foods = [
        sign("pizza", .food, "🍕", .swing, off: "🌶️"), sign("burger", .food, "🍔", .bounce), sign("icecream", .food, "🍦", .float), sign("donut", .food, "🍩", .spin),
        sign("popcorn", .food, "🍿", .shake, off: "🍿"), sign("sushi", .food, "🍣", .jump), sign("avocado", .food, "🥑", .roll),
        MovingSticker(id: "coffee", theme: .food) { pen, p in
            for index in 0..<3 {
                let x = 32 + Double(index) * 13
                pen.line(Path { s in
                    for step in 0...10 {
                        let y = 36 - Double(step) * 2.6, point = CGPoint(x: x + wave(p, 2, Double(step) * 0.08 + Double(index) * 0.3) * 3.5, y: y)
                        if step == 0 { s.move(to: point) } else { s.addLine(to: point) }
                    }
                }, .white.opacity(0.85), 3.4)
            }
            pen.at(48, 64, turn: wave(p) * 3) { pen in
                pen.line(Path { $0.addArc(center: CGPoint(x: 28, y: 0), radius: 10, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false) }, .white, 9)
                pen.line(Path { $0.addArc(center: CGPoint(x: 28, y: 0), radius: 10, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false) }, .brand, 5)
                pen.cut(Path { c in
                    c.move(to: CGPoint(x: -29, y: -20))
                    c.addLine(to: CGPoint(x: 29, y: -20))
                    c.addQuadCurve(to: CGPoint(x: 13, y: 24), control: CGPoint(x: 28, y: 20))
                    c.addLine(to: CGPoint(x: -13, y: 24))
                    c.addQuadCurve(to: CGPoint(x: -29, y: -20), control: CGPoint(x: -28, y: 20))
                }, .brand)
                pen.at(0, 2) { $0.word("T", 21, .white, edge: .clear) }
            }
        },
    ]

    private static let animals = [
        sign("cat", .animals, "😺", .nod, off: "🐾"), sign("dog", .animals, "🐶", .swing, off: "🦴"), sign("frog", .animals, "🐸", .bounce), sign("monkey", .animals, "🙈", .shake),
        sign("unicorn", .animals, "🦄", .float, off: "✨"), sign("penguin", .animals, "🐧", .swing), sign("sloth", .animals, "🦥", .float, off: "💤"), sign("chick", .animals, "🐥", .bounce, off: "🎵"),
        sign("butterfly", .animals, "🦋", .flip),
        MovingSticker(id: "catpeek", theme: .animals) { pen, p in
            // A cat looks up over the edge, blinks and is gone.
            let up = pop(p, from: 0.1, in: 0.2) - smooth(part(p, 0.84, 0.96)), shut = max(0, 1 - abs(p - 0.55) / 0.05)
            pen.at(50, 86 - 40 * up) { pen in
                let head = Path { h in
                    h.addEllipse(in: CGRect(x: -30, y: -22, width: 60, height: 52))
                    h.addPath(Figure.poly([(-28, -4), (-27, -38), (-6, -20)]))
                    h.addPath(Figure.poly([(28, -4), (27, -38), (6, -20)]))
                }
                pen.cut(head, night)
                for side in [-1.0, 1] {
                    let open = 9 * (1 - shut * 0.9)
                    pen.fill(Path(ellipseIn: CGRect(x: side * 12 - 8, y: -open, width: 16, height: open * 2)), yellow)
                    pen.fill(Path(ellipseIn: CGRect(x: side * 12 - 2, y: -open * 0.85, width: 4, height: open * 1.7)), night)
                }
                pen.fill(Figure.poly([(-3.5, 11), (3.5, 11), (0, 15)]), pink)
            }
            for side in [-1.0, 1] where up > 0.5 { pen.at(50 + side * 30, 88) { $0.cut(Path(ellipseIn: CGRect(x: -9, y: -7, width: 18, height: 15)), night, edge: 4) } }
        },
    ]

    private static let travels = [
        sign("rocket", .travel, "🚀", .shake, off: "⭐️"), sign("palm", .travel, "🌴", .swing), sign("rainbow", .travel, "🌈", .pop, off: "✨"), sign("camp", .travel, "🏕️", .pulse, off: "✨"),
        sign("beach", .travel, "🏖️", .nod, off: "☀️"),
        MovingSticker(id: "plane", theme: .travel) { pen, p in
            // It flies through from the left, with its line behind it.
            let x = -22 + p * 144, y = 62 - p * 30 + wave(p, 2) * 4
            for step in 1..<8 {
                let back = Double(step) * 9
                pen.dot(x - 8 - back, y + 4 + back * 0.21, 2.6, .white.opacity(0.9 - Double(step) * 0.11))
            }
            pen.at(x, y, turn: 33) { $0.emoji("✈️", 38) }
        },
        MovingSticker(id: "rain", theme: .travel) { pen, p in
            for index in 0..<9 {
                let q = (p * 2 + Double(index * 5 % 9) / 9).truncatingRemainder(dividingBy: 1), x = 22 + Double(index) * 7
                pen.line(Figure.poly([(x, 52 + q * 40), (x - 2, 60 + q * 40)], closed: false), blue.opacity(min(1, (1 - q) * 3)), 3.4)
            }
            pen.at(50 + wave(p) * 3, 38) { $0.emoji("☁️", 66) }
        },
        MovingSticker(id: "pin", theme: .travel) { pen, p in
            let down = pop(p, from: 0.05, in: 0.24), away = part(p, 0.92, 1)
            for ring in 0..<2 {
                let q = part(p, 0.24 + Double(ring) * 0.2, 0.75 + Double(ring) * 0.15)
                pen.line(Path(ellipseIn: CGRect(x: 50 - 34 * q, y: 84 - 11 * q, width: 68 * q, height: 22 * q)), .white.opacity(1 - q), 3)
            }
            pen.at(50, 84 - 70 * (1 - min(1, down)), opacity: 1 - away) { pen in
                pen.cut(Path { d in
                    d.move(to: .zero)
                    d.addCurve(to: CGPoint(x: -23, y: -42), control1: CGPoint(x: -5, y: -16), control2: CGPoint(x: -23, y: -24))
                    d.addArc(center: CGPoint(x: 0, y: -42), radius: 23, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                    d.addCurve(to: .zero, control1: CGPoint(x: 23, y: -24), control2: CGPoint(x: 5, y: -16))
                }, .brand)
                pen.dot(0, -42, 9.5, .white)
            }
        },
    ]

    private static let sports = [
        sign("football", .sport, "⚽️", .roll), sign("basketball", .sport, "🏀", .bounce), sign("muscle", .sport, "💪", .pulse, off: "🔥"), sign("trophy", .sport, "🏆", .pop, off: "✨"),
    ]
}
