import Foundation

/// Our own tag, in place of a hashtag: an invisible mark (U+2063, "invisible separator") followed straight away by a
/// word. The button with the logo's seven puts the mark in; it shows nowhere, so the text only shows the word, and an
/// ordinary "7" in "7 dni" or "7up" never turns into a tag. Tags written with the earlier visible mark, the raised
/// seven (U+2077), still count.
enum Tags {
    static let marker: Character = "\u{2063}"
    static let markerString = "\u{2063}"
    private static let legacyMarker: Character = "\u{2077}"
    private static let maxLength = 30

    static func isMarker(_ character: Character) -> Bool { character == marker || character == legacyMarker }

    /// The text without the marks, for places that show it as one line of plain words.
    static func plain(_ text: String) -> String { text.filter { !isMarker($0) } }

    /// A title from a caption: the text without the tags at its end. One inside a sentence stays as a word of it.
    static func title(_ text: String) -> String {
        var rest = Substring(text)
        while let at = rest.lastIndex(where: isMarker),
              rest[rest.index(after: at)...].allSatisfy({ isWordCharacter($0) || $0.isWhitespace }) {
            // Words written after the tag belong to the sentence.
            guard rest[rest.index(after: at)...].split(whereSeparator: \.isWhitespace).count < 2 else { break }
            rest = rest[..<at]
        }
        let title = plain(String(rest)).trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? plain(text) : title
    }

    /// Letters, digits and "_" make up a word; the marker itself never does.
    private static func isWordCharacter(_ character: Character) -> Bool {
        !isMarker(character) && (character.isLetter || character.isNumber || character == "_")
    }

    /// Every tag in the text in order, lowercased, without the marker and without repeats.
    static func tags(in text: String) -> [String] {
        var result: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            guard isMarker(text[index]) else {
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
        guard let first = trimmed.first, isMarker(first) else { return nil }
        let word = trimmed.filter { !isMarker($0) }.lowercased()
        return word.isEmpty ? nil : word
    }

    /// True when the text has a tag that starts with the term.
    static func matches(_ term: String, in text: String) -> Bool {
        tags(in: text).contains { $0.hasPrefix(term) }
    }

    /// The text with the marker added at the end: after a space when the last word is not finished.
    static func insertingMarker(into text: String) -> String {
        guard let last = text.last else { return markerString }
        if isMarker(last) { return text }
        return last.isWhitespace ? text + markerString : text + " " + markerString
    }

    /// The tag word being typed at the end of the text (after the last marker, no space yet), lowercased; nil when
    /// the end of the text is not a tag in the making.
    static func activeWord(in text: String) -> String? {
        guard let at = text.lastIndex(where: isMarker) else { return nil }
        let tail = text[text.index(after: at)...]
        guard !tail.contains(where: { $0.isWhitespace }), tail.allSatisfy(isWordCharacter) else { return nil }
        return tail.lowercased()
    }

    /// The text with the word being typed replaced by a whole tag, and a space after it.
    static func completing(_ tag: String, in text: String) -> String {
        guard let at = text.lastIndex(where: isMarker) else { return text }
        return String(text[..<at]) + markerString + tag + " "
    }

    /// The text without a mark that stands at its very end (the button taken back before any letter was typed).
    static func removingTrailingMarker(from text: String) -> String {
        guard let last = text.last, isMarker(last) else { return text }
        return String(text.dropLast())
    }

    /// The link a tag opens: trendy-text://t/<tag>.
    static func url(for tag: String) -> URL? {
        let encoded = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? tag
        return URL(string: "trendy-text://t/" + encoded)
    }
}

/// How often a tag has been used (in captions and comments), as counted by the Cloud Functions.
struct TagUsage: Identifiable, Hashable {
    let name: String
    let count: Int
    var id: String { name }
}
