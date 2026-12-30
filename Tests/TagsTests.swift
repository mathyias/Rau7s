import Foundation

@main
struct TagsTests {
    static func main() {
        let m = Tags.markerString
        precondition(Tags.title("Kto lepiej? \(m)latteart") == "Kto lepiej?")
        precondition(Tags.title("\(m)kawa") == "kawa")
        precondition(Tags.title("Moja \(m)kawa, rano") == "Moja kawa, rano")
        precondition(Tags.title("Hej \(m)kawa \(m)rano ") == "Hej")
        precondition(Tags.title("Moja \(m)kawa bez cukru") == "Moja kawa bez cukru")
        precondition(Tags.tags(in: "Piękny dzień \(m)Wakacje i \(m)morze!") == ["wakacje", "morze"])
        precondition(Tags.tags(in: "7 dni w 7up, 7wakacje") == [])
        precondition(Tags.tags(in: "\(m)wakacje \(m)Wakacje") == ["wakacje"])
        precondition(Tags.tags(in: "\(m) \(m)\(m)abc") == ["abc"])
        precondition(Tags.tags(in: "\(m)łódź_2026.") == ["łódź_2026"])
        precondition(Tags.tags(in: "\(m)" + String(repeating: "a", count: 31)) == [])
        precondition(Tags.term(from: "  \(m)Wak ") == "wak")
        precondition(Tags.term(from: "wak") == nil)
        precondition(Tags.term(from: m) == nil)
        precondition(Tags.matches("wak", in: "ładnie \(m)wakacje") == true)
        precondition(Tags.matches("wak", in: "wakacje bez znaku") == false)
        precondition(Tags.insertingMarker(into: "") == m)
        precondition(Tags.insertingMarker(into: "ala ") == "ala " + m)
        precondition(Tags.insertingMarker(into: "ala") == "ala " + m)
        precondition(Tags.insertingMarker(into: "ala " + m) == "ala " + m)
        precondition(Tags.url(for: "wakacje")?.absoluteString == "trendy-text://t/wakacje")
        precondition(Tags.url(for: "łódź")?.lastPathComponent == "łódź")
        precondition(Tags.activeWord(in: "ala \(m)Wak") == "wak")
        precondition(Tags.activeWord(in: "ala \(m)wak ") == nil)
        precondition(Tags.activeWord(in: "ala wak") == nil)
        precondition(Tags.activeWord(in: "ala \(m)") == "")
        precondition(Tags.completing("wakacje", in: "ala \(m)wa") == "ala \(m)wakacje ")
        precondition(Tags.completing("wakacje", in: "ala") == "ala")
        // The earlier visible mark still makes a tag; the new one is invisible.
        precondition(Tags.tags(in: "ala \u{2077}wakacje") == ["wakacje"])
        precondition(Tags.term(from: "\u{2077}Wak") == "wak")
        precondition(Tags.removingTrailingMarker(from: "ala \(m)") == "ala ")
        precondition(Tags.removingTrailingMarker(from: "ala") == "ala")
        precondition(Tags.markerString.unicodeScalars.first?.value == 0x2063)
        print("TagsTests passed")
    }
}
