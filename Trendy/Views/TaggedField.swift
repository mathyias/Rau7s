import SwiftUI
import UIKit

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
        // The classic text system: its caret and its scrolling to the caret are predictable in a field that is sized
        // by SwiftUI, which the newer one is not.
        let view = UITextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        // Always scrollable: the field is as high as its lines (or the room it is given) and what does not fit
        // scrolls, with the caret kept in view by the text view itself.
        view.isScrollEnabled = true
        view.alwaysBounceVertical = false
        view.showsVerticalScrollIndicator = false
        view.tintColor = UIColor(Color.brand)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.sync(view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sync(view)
        // The field may have been given a different height: keep the caret in sight once it is laid out.
        DispatchQueue.main.async {
            if view.isFirstResponder { view.scrollRangeToVisible(view.selectedRange) }
        }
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
        return CGSize(width: width, height: min(max(natural, least), most).rounded(.up))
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
            let person: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: font.pointSize, weight: .semibold),
                .foregroundColor: UIColor(Color.mention)
            ]
            // The @ stays in the text, so that a tag of a person is still found, but takes no room and shows nothing.
            let hidden: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 0.01), .foregroundColor: UIColor.clear]
            storage.beginEditing()
            let all = NSRange(location: 0, length: storage.length)
            // The name being typed after an @ already shows as a tagged person (as a tag does while it is typed).
            let typing = Mentions.activeQuery(in: storage.string) != nil
            storage.addAttributes(base, range: all)
            let text = storage.string as NSString
            for match in Self.pattern?.matches(in: storage.string, range: all) ?? [] {
                let range = match.range
                if text.character(at: range.location) == 0x40 {
                    let name = text.substring(with: NSRange(location: range.location + 1, length: range.length - 1))
                    if parent.known(name) || (typing && NSMaxRange(range) == storage.length) {
                        // A tagged person: the @ is hidden and the name shows in green, apart from a tag.
                        storage.addAttributes(hidden, range: NSRange(location: range.location, length: 1))
                        storage.addAttributes(person, range: NSRange(location: range.location + 1, length: range.length - 1))
                    }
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
            view.scrollRangeToVisible(view.selectedRange)
        }

        func textViewDidBeginEditing(_ view: UITextView) {
            if !parent.focused { parent.focused = true }
        }

        func textViewDidEndEditing(_ view: UITextView) {
            if parent.focused { parent.focused = false }
        }
    }
}
