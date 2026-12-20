import SwiftUI
import UIKit

/// The mark of a tag: a rounded tile in the accent colour with a heavy, rounded 7 in it. It is the tag button and
/// the sign of tags in Discover. `inverted` turns it round (a white tile, the accent colour for the 7), for a lit button.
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
            .overlay {
                Text("7")
                    .font(.system(size: size * 0.74, weight: .black, design: .rounded))
                    .foregroundStyle(inverted ? Color.brand : Color.white)
                    .rotationEffect(.degrees(180 * turn))
                    .accessibilityHidden(true)
            }
            .frame(width: size, height: size)
    }
}

/// A text field in which the words that are tags and the people tagged with @ stand out as you write them.
/// A tag has an invisible mark in front of it; only its word shows, in the accent colour, and no sign stands beside it.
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
        let least = font.lineHeight + inset
        // The field never grows past its lines, and never past the room it is given (above a keyboard on a short
        // screen that is less than four lines): what does not fit scrolls, and the caret stays in view.
        let room = proposal.height.map { $0.isFinite ? $0 : CGFloat.infinity } ?? CGFloat.infinity
        let most = min(font.lineHeight * CGFloat(maxLines) + inset, max(least, room))
        let height = min(max(natural, least), most).rounded(.up)
        let scrolls = natural > height + 0.5
        if uiView.isScrollEnabled != scrolls { uiView.isScrollEnabled = scrolls }
        return CGSize(width: width, height: height)
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var parent: TaggedTextView
        private static let pattern = try? NSRegularExpression(pattern: "@[A-Za-z0-9._]{1,30}|[\u{2063}\u{2077}][\\p{L}\\p{N}_]{1,30}")

        init(_ parent: TaggedTextView) { self.parent = parent }

        private func plain(_ view: UITextView) -> String { view.textStorage.string }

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

        /// Sets the words of tags and the names of tagged people in the accent colour. The mark before a tag stays
        /// invisible.
        private func style(_ view: UITextView) {
            let storage = view.textStorage
            let font = UIFont.preferredFont(forTextStyle: .body)
            let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.label]
            let accent: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: font.pointSize, weight: .semibold),
                .foregroundColor: UIColor(Color.brand)
            ]
            storage.beginEditing()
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

        func textViewDidChange(_ view: UITextView) {
            if view.markedTextRange == nil { style(view) }
            let value = plain(view)
            if parent.text != value { parent.text = value }
            // Past the last visible line the field scrolls; keep the place being typed at in view.
            if view.isScrollEnabled { view.scrollRangeToVisible(view.selectedRange) }
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            if !parent.focused { parent.focused = true }
        }

        func textViewDidEndEditing(_ view: UITextView) {
            if parent.focused { parent.focused = false }
        }
    }
}
