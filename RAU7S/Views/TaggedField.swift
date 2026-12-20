import SwiftUI
import UIKit

/// The corner of the 7 (an L turned over), drawn with round ends. `turn` 0 is the 7, 1 is the L it comes from.
struct TagGlyph: View {
    var size: CGFloat = 20
    var turn: Double = 0

    var body: some View {
        SevenCorner()
            .stroke(style: StrokeStyle(lineWidth: size * 0.22, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(180 * turn))
            .accessibilityHidden(true)
    }
}

private struct SevenCorner: Shape {
    func path(in rect: CGRect) -> Path {
        // The three points are symmetric about the centre, so a half turn makes the L out of the 7.
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.minY + rect.height * 0.2))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.8, y: rect.minY + rect.height * 0.2))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.8, y: rect.minY + rect.height * 0.8))
        return path
    }
}

/// The mark of a tag: a rounded tile in the accent colour with the 7 in it. It stands in front of every tag in
/// the field you type in. `inverted` turns it round (a white tile, the accent colour for the 7), for a lit button.
struct TagBadge: View {
    var size: CGFloat = 22
    var turn: Double = 0
    var inverted = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
        shape
            .fill(inverted
                  ? AnyShapeStyle(Color.white)
                  : AnyShapeStyle(LinearGradient(colors: [Color.brand.opacity(0.8), Color.brand], startPoint: .top, endPoint: .bottom)))
            .overlay { shape.strokeBorder(Color.white.opacity(inverted ? 0 : 0.25), lineWidth: max(0.5, size * 0.04)) }
            .overlay { TagGlyph(size: size * 0.62, turn: turn).foregroundStyle(inverted ? Color.brand : Color.white) }
            .frame(width: size, height: size)
    }
}

/// A text field in which the words that are tags and the people tagged with @ stand out as you write them.
/// A tag has the mark in front of it; the mark is the logo in the field and an invisible character in the text.
struct TagField: View {
    @EnvironmentObject private var store: SocialStore
    let placeholder: LocalizedStringKey
    @Binding var text: String
    @Binding var focused: Bool
    var maxLines = 4

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.body)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.vertical, 8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            TaggedTextView(text: $text, focused: $focused, maxLines: maxLines,
                           known: { store.person(handle: $0) != nil })
        }
    }
}

struct TaggedTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    var maxLines: Int
    var known: (String) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.isScrollEnabled = false
        view.tintColor = UIColor(Color.brand)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.sync(view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sync(view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? $0 : 280 } ?? 280
        let font = UIFont.preferredFont(forTextStyle: .body)
        let inset = uiView.textContainerInset.top + uiView.textContainerInset.bottom
        let natural = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let most = font.lineHeight * CGFloat(maxLines) + inset
        let scrolls = natural > most + 0.5
        if uiView.isScrollEnabled != scrolls { uiView.isScrollEnabled = scrolls }
        return CGSize(width: width, height: min(max(natural, font.lineHeight + inset), most).rounded(.up))
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var parent: TaggedTextView
        private static var logos: [String: UIImage] = [:]
        private static let pattern = try? NSRegularExpression(pattern: "@[A-Za-z0-9._]{1,30}|[\u{FFFC}\u{2077}][\\p{L}\\p{N}_]{1,30}")

        init(_ parent: TaggedTextView) { self.parent = parent }

        /// What the field holds as plain text: the logo is the invisible mark again.
        private func plain(_ view: UITextView) -> String {
            view.textStorage.string.replacingOccurrences(of: "\u{FFFC}", with: Tags.markerString)
        }

        /// Brings the field in line with the text and the focus it is given.
        func sync(_ view: UITextView) {
            if plain(view) != parent.text {
                // Changed from outside: the tag button, a suggestion that was chosen, a draft that was sent.
                view.attributedText = NSAttributedString(string: parent.text)
                style(view)
                view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
                view.invalidateIntrinsicContentSize()
            }
            if parent.focused != view.isFirstResponder {
                let wanted = parent.focused
                DispatchQueue.main.async {
                    if wanted { view.becomeFirstResponder() } else { view.resignFirstResponder() }
                }
            }
        }

        /// Puts the logo where a mark stands and sets tags and tagged people in the accent colour.
        private func style(_ view: UITextView) {
            let storage = view.textStorage
            let font = UIFont.preferredFont(forTextStyle: .body)
            let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
            let accent: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: font.pointSize, weight: .semibold),
                .foregroundColor: UIColor(Color.brand)
            ]
            storage.beginEditing()
            // A mark that came in as a plain character (pasted, or from a draft) becomes the logo.
            let raw = storage.string as NSString
            var marks: [Int] = []
            for index in 0..<raw.length where raw.character(at: index) == 0x2063 { marks.append(index) }
            for index in marks.reversed() {
                storage.replaceCharacters(in: NSRange(location: index, length: 1), with: logo(for: font, scale: view.traitCollection.displayScale))
            }
            let all = NSRange(location: 0, length: storage.length)
            storage.addAttributes(base, range: all)
            let text = storage.string as NSString
            for match in Self.pattern?.matches(in: storage.string, range: all) ?? [] {
                let range = match.range
                if text.character(at: range.location) == 0x40 {
                    let name = text.substring(with: NSRange(location: range.location + 1, length: range.length - 1))
                    if parent.known(name) { storage.addAttributes(accent, range: range) }
                } else {
                    storage.addAttributes(accent, range: NSRange(location: range.location + 1, length: range.length - 1))
                }
            }
            storage.endEditing()
            view.typingAttributes = base
        }

        private func logo(for font: UIFont, scale: CGFloat) -> NSAttributedString {
            let side = (font.capHeight + 7).rounded()
            let key = "\(side)@\(scale)"
            let image: UIImage
            if let cached = Self.logos[key] {
                image = cached
            } else {
                let renderer = ImageRenderer(content: TagBadge(size: side))
                renderer.scale = scale
                image = renderer.uiImage ?? UIImage()
                Self.logos[key] = image
            }
            let attachment = NSTextAttachment()
            attachment.image = image
            attachment.bounds = CGRect(x: 0, y: (font.capHeight - side) / 2, width: side, height: side)
            return NSAttributedString(attachment: attachment)
        }

        func textViewDidChange(_ view: UITextView) {
            if view.markedTextRange == nil { style(view) }
            let value = plain(view)
            if parent.text != value { parent.text = value }
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            if !parent.focused { parent.focused = true }
        }

        func textViewDidEndEditing(_ view: UITextView) {
            if parent.focused { parent.focused = false }
        }
    }
}
