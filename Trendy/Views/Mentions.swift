import SwiftUI

/// Tagging people with @handle: highlighted in text, suggested while typing.
enum Mentions {
    private static let pattern = try? NSRegularExpression(pattern: "@[A-Za-z0-9._]{1,30}|[\u{2063}\u{2077}][\\p{L}\\p{N}_]{1,30}")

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

    /// The text with every known @handle shown as its name in green and tappable (the link is opened by FeedView).
    static func attributed(_ text: String, linked: Bool = true, bright: Bool = false, known: (String) -> Bool) -> AttributedString {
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
            if let first = text[range].first, Tags.isMarker(first) {
                // A tag of ours: only the word shows (the mark is invisible), in the accent colour, opening the search.
                if let tag = Tags.tags(in: String(text[range])).first {
                    piece = AttributedString(name)
                    piece.foregroundColor = bright ? Color.brandOnPicture : Color.brand
                    piece.inlinePresentationIntent = .stronglyEmphasized
                    if linked { piece.link = Tags.url(for: tag) }
                }
            } else if let person = [name, name.trimmingDots].first(where: { !$0.isEmpty && known($0) }) {
                // A tagged person: only the name shows (no @), in green.
                piece = AttributedString(person)
                piece.foregroundColor = Color.mention
                piece.inlinePresentationIntent = .stronglyEmphasized
                if linked { piece.link = URL(string: "trendy-text://u/" + person.lowercased()) }
                // A full stop that ends the sentence is not part of the name; it stays as plain text.
                piece += AttributedString(String(name.dropFirst(person.count)))
            }
            result += piece
            cursor = range.upperBound
        }
        if cursor < text.endIndex { result += AttributedString(String(text[cursor...])) }
        return result
    }
}

private extension String {
    /// The text without the full stops at its end.
    var trimmingDots: String {
        var text = self
        while text.hasSuffix(".") { text.removeLast() }
        return text
    }
}

private struct OverPicture: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Words that stand on a picture: their tags take a lighter shade of the accent.
    var overPicture: Bool {
        get { self[OverPicture.self] }
        set { self[OverPicture.self] = newValue }
    }
}

/// Plain text in which tagged people stand out.
struct MentionText: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.overPicture) private var overPicture
    let text: String
    /// False inside something that is tapped as a whole (a preview): the words keep their colour but are no links.
    let linked: Bool

    init(_ text: String, linked: Bool = true) {
        self.text = text
        self.linked = linked
    }

    var body: some View {
        Text(Mentions.attributed(text, linked: linked, bright: overPicture) { store.person(handle: $0) != nil })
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
                                    VerifiedMark(person: person).font(.footnote)
                                }
                                .padding(.leading, 6).padding(.trailing, 12)
                                .frame(minHeight: 36)
                                .background(Color.surface, in: Tile())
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

/// The sign of tags in a dot. Lit, it jumps and turns white on the accent colour. The tag button and the tag scope of
/// Discover are this.
struct TagDot: View {
    var lit: Bool
    var size: CGFloat = 36
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TagMark(height: size * 0.42)
            .foregroundStyle(lit ? Color.white : Color.textPrimary)
            .scaleEffect(lit && !reduceMotion ? 1.12 : 1)
            .frame(width: size, height: size)
            .liquidGlass(Tile(), tint: lit ? Color.brand : nil, interactive: true)
            .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.6), value: lit)
            .accessibilityHidden(true)
    }
}

/// The tag button: a tap starts a tag (an invisible mark goes into the text); while the word of the tag is being
/// typed the dot is lit and lively, and a space ends the tag and calms it down.
struct TagButton: View {
    @Binding var text: String

    var body: some View {
        let word = Tags.activeWord(in: text)
        Button {
            text = word == "" ? Tags.removingTrailingMarker(from: text) : Tags.insertingMarker(into: text)
        } label: {
            TagDot(lit: word != nil)
                .contentShape(Tile())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dodaj znacznik")
        .accessibilityAddTraits(word != nil ? .isSelected : [])
    }
}

/// Starts tagging a person: puts an @ at the end of the text (and takes it back when nothing was typed after it).
struct MentionButton: View {
    @Binding var text: String

    var body: some View {
        let query = Mentions.activeQuery(in: text)
        let lit = query != nil
        Button {
            if query == "" {
                text = String(text.dropLast())
            } else if let last = text.last, !last.isWhitespace {
                text += " @"
            } else {
                text += "@"
            }
        } label: {
            Image(systemName: "at")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(lit ? Color.white : Color.brand)
                .frame(width: 36, height: 36)
                .liquidGlass(Tile(), tint: lit ? Color.brand : nil, interactive: true)
                .contentShape(Tile())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Oznacz osobę")
        .accessibilityAddTraits(lit ? .isSelected : [])
    }
}

/// How a count is written: 950, 1,2 tys., 3,4 mln (as the language of the phone writes it).
func shortCount(_ count: Int) -> String {
    count.formatted(.number.notation(.compactName))
}

/// Tags that start like the word being typed, the most used first, each with its number of uses.
struct TagSuggestions: View {
    @EnvironmentObject private var store: SocialStore
    @Binding var text: String
    @State private var found: [TagUsage] = []

    var body: some View {
        let word = Tags.activeWord(in: text)
        Group {
            if word != nil, !found.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(found) { item in
                            Button { text = Tags.completing(item.name, in: text) } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(item.name).font(.footnote.weight(.semibold))
                                    Text("Użyć: \(shortCount(item.count))")
                                        .font(.caption2).foregroundStyle(Color.textSecondary)
                                }
                                .foregroundStyle(Color.textPrimary)
                                .padding(.horizontal, 12).frame(minHeight: 40)
                                .background(Color.surface, in: Tile())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.name)
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .scrollIndicators(.hidden)
            }
        }
        .task(id: word) {
            found = []
            guard let word, !word.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            found = await store.tagSuggestions(prefix: word)
        }
    }
}

/// The top of a tag's search: the tag and how many times it has been used.
struct TagHeader: View {
    @EnvironmentObject private var store: SocialStore
    let tag: String
    @State private var count: Int?

    var body: some View {
        HStack(spacing: 12) {
            TagMark(height: 30).foregroundStyle(Color.brand).frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(tag).font(.heading(20)).lineLimit(1)
                if let count, count > 0 {
                    Text("Użyć: \(shortCount(count))").font(.subheadline).foregroundStyle(Color.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .task(id: tag) { count = await store.tagCount(tag) }
    }
}

/// One tag in a list: our sign, the tag and how many times it has been used.
struct TagRow: View {
    let item: TagUsage

    var body: some View {
        NavigationLink(value: Route.tag(item.name)) {
            HStack(spacing: 12) {
                TagMark(height: 20).foregroundStyle(Color.brand).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text("Użyć: \(shortCount(item.count))").font(.caption).foregroundStyle(Color.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.textSecondary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.name)
    }
}
