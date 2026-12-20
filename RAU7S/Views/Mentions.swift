import SwiftUI

/// Tagging people with @handle: highlighted in text, suggested while typing.
enum Mentions {
    private static let pattern = try? NSRegularExpression(pattern: "@[A-Za-z0-9._]{1,30}|\u{2077}[\\p{L}\\p{N}_]{1,30}")

    /// The word being typed at the end of the text, if it starts with an @ that begins a word.
    static func activeQuery(in text: String) -> String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        let tail = text[text.index(after: at)...]
        if tail.contains(where: { $0 == " " || $0 == "\n" }) { return nil }
        if at > text.startIndex {
            let before = text[text.index(before: at)]
            guard before == " " || before == "\n" else { return nil }
        }
        return String(tail)
    }

    /// Replaces the word being typed with the chosen handle (which already includes its @).
    static func insert(_ handle: String, in text: String) -> String {
        guard let at = text.lastIndex(of: "@") else { return text }
        return String(text[..<at]) + handle + " "
    }

    /// The text with every known @handle in the accent colour and tappable (the link is opened by FeedView).
    static func attributed(_ text: String, known: (String) -> Bool) -> AttributedString {
        var result = AttributedString()
        var cursor = text.startIndex
        let matches = pattern?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        for match in matches {
            guard let range = Range(match.range, in: text) else { continue }
            if cursor < range.lowerBound {
                result += AttributedString(String(text[cursor..<range.lowerBound]))
            }
            let name = String(text[range].dropFirst())
            var piece = AttributedString(String(text[range]))
            if text[range].first == Tags.marker {
                // A tag of ours: the raised seven and the word, in the accent colour, opening the search.
                if let tag = Tags.tags(in: String(text[range])).first, let link = Tags.url(for: tag) {
                    piece.foregroundColor = Color.brand
                    piece.inlinePresentationIntent = .stronglyEmphasized
                    piece.link = link
                }
            } else if known(name) {
                piece.foregroundColor = Color.brand
                piece.inlinePresentationIntent = .stronglyEmphasized
                piece.link = URL(string: "rauls://u/" + name.lowercased())
            }
            result += piece
            cursor = range.upperBound
        }
        if cursor < text.endIndex { result += AttributedString(String(text[cursor...])) }
        return result
    }
}

/// Plain text in which tagged people stand out.
struct MentionText: View {
    @EnvironmentObject private var store: SocialStore
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(Mentions.attributed(text) { store.person(handle: $0) != nil })
    }
}

/// Friends matching the @word being typed, one tap to tag them.
struct MentionSuggestions: View {
    @EnvironmentObject private var store: SocialStore
    @Binding var text: String

    var body: some View {
        if let query = Mentions.activeQuery(in: text) {
            let matches = store.people
                .filter { store.relation(to: $0) == .friend && store.handle($0).dropFirst().lowercased().hasPrefix(query.lowercased()) }
                .prefix(8)
            if !matches.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(matches), id: \.self) { person in
                            Button { text = Mentions.insert(store.handle(person), in: text) } label: {
                                HStack(spacing: 6) {
                                    Avatar(person: person, size: 24)
                                    Text(store.handle(person)).font(.footnote.weight(.semibold))
                                }
                                .padding(.leading, 6).padding(.trailing, 12)
                                .frame(minHeight: 36)
                                .background(Color.surface, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Oznacz \(store.handle(person))")
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

/// The button with the logo's seven: puts our tag mark into the text, so a plain "7" is never taken for a tag.
struct TagButton: View {
    @Binding var text: String

    var body: some View {
        Button { text = Tags.insertingMarker(into: text) } label: {
            Text(Tags.markerString)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.brand)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dodaj znacznik")
    }
}
