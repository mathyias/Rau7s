import Foundation

/// Our own tag, in place of a hashtag: the small raised seven "⁷" (U+2077) followed straight away by a word, as in
/// "⁷wakacje". It is put in by a button with the logo's seven and is not on the keyboard, so an ordinary "7" in
/// "7 dni" or "7up" never turns into a tag.
enum Tags {
    static let marker: Character = "\u{2077}"
    static let markerString = "\u{2077}"
    private static let maxLength = 30

    /// Letters, digits and "_" make up a word; the marker itself never does.
    private static func isWordCharacter(_ character: Character) -> Bool {
        character != marker && (character.isLetter || character.isNumber || character == "_")
    }

    /// Every tag in the text in order, lowercased, without the marker and without repeats.
    static func tags(in text: String) -> [String] {
        var result: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            guard text[index] == marker else {
                index = text.index(after: index)
                continue
            }
            let start = text.index(after: index)
            var end = start
            while end < text.endIndex, isWordCharacter(text[end]) { end = text.index(after: end) }
            let word = String(text[start..<end]).lowercased()
            if !word.isEmpty, word.count <= maxLength, !result.contains(word) { result.append(word) }
            index = end
        }
        return result
    }

    /// What is asked for when a search starts with the marker: the tag without it, or nil for a plain search.
    static func term(from query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == marker else { return nil }
        let word = trimmed.filter { $0 != marker }.lowercased()
        return word.isEmpty ? nil : word
    }

    /// True when the text has a tag that starts with the term.
    static func matches(_ term: String, in text: String) -> Bool {
        tags(in: text).contains { $0.hasPrefix(term) }
    }

    /// The text with the marker added at the end: after a space when the last word is not finished.
    static func insertingMarker(into text: String) -> String {
        guard let last = text.last else { return markerString }
        if last == marker { return text }
        return last.isWhitespace ? text + markerString : text + " " + markerString
    }

    /// The link a tag opens: rauls://t/<tag>.
    static func url(for tag: String) -> URL? {
        let encoded = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tag
        return URL(string: "rauls://t/" + encoded)
    }
}
