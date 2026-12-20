import Foundation

@main
struct TagsTests {
    static func main() {
        let m = Tags.markerString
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
        precondition(Tags.url(for: "wakacje")?.absoluteString == "rauls://t/wakacje")
        precondition(Tags.url(for: "łódź")?.lastPathComponent == "łódź")
        precondition(Tags.activeWord(in: "ala \(m)Wak") == "wak")
        precondition(Tags.activeWord(in: "ala \(m)wak ") == nil)
        precondition(Tags.activeWord(in: "ala wak") == nil)
        precondition(Tags.activeWord(in: "ala \(m)") == "")
        precondition(Tags.completing("wakacje", in: "ala \(m)wa") == "ala \(m)wakacje ")
        precondition(Tags.completing("wakacje", in: "ala") == "ala")
        print("TagsTests passed")
    }
}
