import Foundation

/// Where in the picture a person is: how much of each field they cover, 0...1, from the top left. Four to five, like a post.
struct PersonGrid: Equatable, Sendable {
    static let columns = 12, rows = 15
    var body = [Float](repeating: 0, count: columns * rows)
    var face = [Float](repeating: 0, count: columns * rows)

    var isEmpty: Bool { !body.contains { $0 > 0.05 } && !face.contains { $0 > 0.05 } }

    /// What several looks at a moving person come to: where they mostly are, and a little where they have been at all.
    static func merged(_ grids: [PersonGrid]) -> PersonGrid {
        guard let first = grids.first, grids.count > 1 else { return grids.first ?? PersonGrid() }
        var result = first
        for index in first.body.indices {
            func both(_ part: (PersonGrid) -> Float) -> Float {
                let values = grids.map(part)
                return 0.5 * (values.max() ?? 0) + 0.5 * values.reduce(0, +) / Float(values.count)
            }
            result.body[index] = both { $0.body[index] }
            result.face[index] = both { $0.face[index] }
        }
        return result
    }

    /// The newest look counts whole, the older ones fade.
    func following(_ old: PersonGrid) -> PersonGrid {
        var result = self
        for index in body.indices {
            result.body[index] = max(body[index], old.body[index] * 0.6)
            result.face[index] = max(face[index], old.face[index] * 0.6)
        }
        return result
    }
}

/// Finds the place for a line of a song where it does not lie on the person. A close face leaves little room, so the line
/// gets smaller there by itself.
enum WordPlacer {
    static let wide = 0.86

    /// How much of the picture a line takes, about.
    static func size(_ text: String, _ style: WordStyle, scale: Double, width: Double) -> (width: Double, height: Double) {
        if style == .beat {
            // The same for all of them, whatever the words: so they have no reason to move.
            return (width, 0.31 * scale)
        }
        let letter = 0.044 * (style == .karaoke ? 1.25 : 1) * scale
        let room = max(1, (width / letter).rounded(.down))
        let lines = max(1, (Double(text.count) * 1.12 / room).rounded(.up))
        return (min(width, Double(text.count) * letter), lines * 0.071 * scale + (style == .plate ? 0.035 : 0))
    }

    static func place(_ text: String, _ style: WordStyle, in grid: PersonGrid, home: (x: Double, y: Double),
                      last: WordSpot? = nil, top: Double = 0.1) -> WordSpot {
        var best = WordSpot(at: 0, x: home.x, y: home.y, scale: 1, width: wide)
        // Nobody there: the words stand where they were put.
        guard !grid.isEmpty else { return last ?? best }
        func cost(x: Double, y: Double, scale: Double, width: Double) -> Double {
            let hidden = covered(grid, x: x, y: y, size(text, style, scale: scale, width: width))
            return hidden.body * 3 + hidden.face * 9 + (1 - scale) * 1.1 + (width < wide ? 0.12 : 0) + abs(y - home.y) * 0.15
        }
        var least = Double.infinity
        let longest = text.split(separator: " ").map(\.count).max() ?? 0
        for scale in [1, 0.85, 0.7, 0.55] {
            for (x, width) in [(0.5, wide), (0.26, 0.44), (0.74, 0.44)] {
                // A word must not be broken in two.
                if width < wide, style != .beat, Double(longest) * 0.05 * scale > width { continue }
                if width < wide, style == .beat, longest > 7 { continue }
                let size = Self.size(text, style, scale: scale, width: width)
                var y = top + size.height / 2
                while y <= 0.9 - size.height / 2 {
                    let price = cost(x: x, y: y, scale: scale, width: width)
                    if price < least {
                        least = price
                        best = WordSpot(at: 0, x: x, y: y, scale: scale, width: width)
                    }
                    y += 0.04
                }
            }
        }
        // Words that jump about cannot be read. They stay in their place until the person really stands on it.
        if let last, last.y - size(text, style, scale: last.scale, width: last.width).height / 2 >= top - 0.01,
           cost(x: last.x, y: last.y, scale: last.scale, width: last.width) < least + 0.5 { return last }
        return best
    }

    /// How much of the place is taken by the person, and how much by the face alone.
    static func covered(_ grid: PersonGrid, x: Double, y: Double, _ size: (width: Double, height: Double)) -> (body: Double, face: Double) {
        let cell = (width: 1 / Double(PersonGrid.columns), height: 1 / Double(PersonGrid.rows))
        var body = 0.0, face = 0.0, count = 0.0
        for row in 0..<PersonGrid.rows {
            guard abs((Double(row) + 0.5) * cell.height - y) < (size.height + cell.height) / 2 else { continue }
            for column in 0..<PersonGrid.columns
            where abs((Double(column) + 0.5) * cell.width - x) < (size.width + cell.width) / 2 {
                body += Double(grid.body[row * PersonGrid.columns + column])
                face += Double(grid.face[row * PersonGrid.columns + column])
                count += 1
            }
        }
        return count == 0 ? (0, 0) : (body / count, face / count)
    }

    /// Behind the person the words are large, so that enough of them is seen on both sides.
    static func behind(_ text: String, _ style: WordStyle, x: Double, y: Double) -> WordSpot {
        WordSpot(at: 0, x: x, y: y, scale: style == .beat ? 1.7 : text.count <= 12 ? 1.9 : text.count <= 26 ? 1.55 : 1.25, width: 0.96)
    }

    /// A place for every line, knowing where the person is during all of it. Times are counted from the start of the film;
    /// a photo is one look that holds for the whole song.
    static func spots(_ lines: [SongLine], start: Double, music: (style: WordStyle, x: Double, y: Double),
                      looks: [(time: Double, grid: PersonGrid)], length: Double?) -> [WordSpot] {
        var result: [WordSpot] = []
        // One place for the whole film, if there is one. Only where the person comes to stand on it do the words move.
        let longest = lines.map(\.text).max { $0.count < $1.count } ?? ""
        let whole = place(longest, music.style, in: .merged(looks.map(\.grid)), home: (music.x, music.y))
        for (index, line) in lines.enumerated() where !line.text.isEmpty {
            let from = line.at - start
            if let length, from >= length { break }
            let to = lines.indices.contains(index + 1) ? lines[index + 1].at - start : from + 4
            let seen = length == nil ? looks : looks.filter { $0.time >= from - 0.3 && $0.time <= to + 0.3 }
            var spot = place(line.text, music.style, in: .merged(seen.map(\.grid)), home: (music.x, music.y), last: result.last ?? whole)
            spot.at = max(0, from)
            result.append(spot)
        }
        return result
    }
}
