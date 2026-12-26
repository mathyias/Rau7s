import Foundation

@main
struct WordRoomTests {
    private static func check(_ value: Bool, line: UInt = #line) { precondition(value, "line \(line)") }

    /// A person as an ellipse of the picture, with a face in it.
    private static func person(x: Double, y: Double, width: Double, height: Double, face: Double) -> PersonGrid {
        var grid = PersonGrid()
        for row in 0..<PersonGrid.rows {
            for column in 0..<PersonGrid.columns {
                let px = (Double(column) + 0.5) / Double(PersonGrid.columns), py = (Double(row) + 0.5) / Double(PersonGrid.rows)
                let index = row * PersonGrid.columns + column
                if pow((px - x) / width, 2) + pow((py - y) / height, 2) < 1 { grid.body[index] = 1 }
                if pow((px - x) / face, 2) + pow((py - (y - height * 0.6)) / (face * 0.9), 2) < 1 { grid.face[index] = 1 }
            }
        }
        return grid
    }

    static func main() {
        let home = (x: 0.5, y: 0.62), text = "I gave chase but then I let you win"
        func hidden(_ spot: WordSpot, _ grid: PersonGrid) -> (body: Double, face: Double) {
            WordPlacer.covered(grid, x: spot.x, y: spot.y, WordPlacer.size(text, .line, scale: spot.scale, width: spot.width))
        }
        // Nobody: where it was put.
        let nobody = WordPlacer.place(text, .line, in: PersonGrid(), home: home)
        check(nobody.x == 0.5 && nobody.y == 0.62 && nobody.scale == 1)
        // Somebody in the middle: the words go off them and stay large.
        let middle = person(x: 0.5, y: 0.68, width: 0.2, height: 0.34, face: 0.1)
        let over = WordPlacer.place(text, .line, in: middle, home: home)
        check(hidden(over, middle).body < 0.1 && hidden(over, middle).face == 0 && over.scale >= 0.7)
        // Somebody on the left: the free side is on the right, or over them.
        let left = person(x: 0.2, y: 0.5, width: 0.22, height: 0.5, face: 0.12)
        check(hidden(WordPlacer.place(text, .line, in: left, home: home), left).body < 0.15)
        // A close face: smaller words, off the face.
        let close = person(x: 0.5, y: 0.6, width: 0.6, height: 0.52, face: 0.42)
        let small = WordPlacer.place(text, .line, in: close, home: home)
        check(small.scale < 1 && hidden(small, close).face < 0.1)
        // Always inside the picture.
        for grid in [middle, left, close] {
            for style in WordStyle.allCases {
                let spot = WordPlacer.place(text, style, in: grid, home: home)
                let size = WordPlacer.size(text, style, scale: spot.scale, width: spot.width)
                check(spot.y - size.height / 2 > 0.05 && spot.y + size.height / 2 < 0.95)
            }
        }
        // Somebody who sways a little does not move the words; somebody who walks onto them does.
        for style in WordStyle.allCases {
            let first = WordPlacer.place(text, style, in: middle, home: home)
            let swayed = person(x: 0.55, y: 0.66, width: 0.2, height: 0.34, face: 0.1)
            check(WordPlacer.place(text, style, in: swayed, home: home, last: first) == first)
            check(WordPlacer.place(text, style, in: PersonGrid(), home: home, last: first) == first)
            check(WordPlacer.place(text, style, in: person(x: 0.5, y: 0.4, width: 0.3, height: 0.4, face: 0.16), home: home, last: first) != first)
        }
        // A place for every line, kept as text and read back.
        let lines = [SongLine(at: 10, text: "one"), SongLine(at: 12, text: ""), SongLine(at: 13, text: "two"), SongLine(at: 30, text: "late")]
        let spots = WordPlacer.spots(lines, start: 10, music: (.line, 0.5, 0.62), looks: [(0, middle), (3, left)], length: 9)
        check(spots.map(\.at) == [0, 3])
        let read = WordSpot.read(WordSpot.pack(spots))
        check(read.count == 2 && read[1].at == 3 && abs(read[0].y - spots[0].y) < 0.01)
        check(WordSpot.read("nan 1 1 1 1\n0 9 9 9 9\nx").map(\.x) == [1])
        var music = PostMusic(song: "a", start: 10)
        music.place = .avoid
        music.spots = spots
        check(music.spot(at: 1)?.at == 0 && music.spot(at: 2.9)?.at == 3 && PostMusic(song: "a", start: 0).spot(at: 1) == nil)
        print("Word room tests passed")
    }
}
