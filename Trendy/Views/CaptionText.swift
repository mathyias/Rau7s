import SwiftUI

/// How long a caption may be.
enum CaptionSize {
    static let most = 2200
    /// From here on it is said how much room is left.
    static let near = 2000
}

/// The first lines of a caption. When there is more of it, its last line ends with a word that opens the rest.
struct CaptionText: View {
    let text: String
    let lines: Int
    var linked = true
    /// The colour of the word at its end.
    var quiet = Color.textSecondary
    @Binding var cut: Bool
    /// How high all of it is.
    @Binding var whole: CGFloat
    let open: () -> Void
    @State private var short: CGFloat = 0
    /// A few words fit in any case and need no measuring.
    private var long: Bool { text.count > 40 || text.contains("\n") }
    private var tappable: Bool { linked && CaptionText.tappable(text) }
    /// There is somebody or a tag in it.
    static func tappable(_ text: String) -> Bool { text.contains("@") || !Tags.tags(in: text).isEmpty }
    private var more: Text { Text(verbatim: "… ") + Text("więcej").fontWeight(.semibold) }

    var body: some View {
        MentionText(text, linked: linked).lineLimit(lines).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { short = $0; compare() }
            .background(alignment: .top) {
                if long {
                    MentionText(text, linked: false).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        .hidden().accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { whole = $0; compare() }
                        // A hair wider than the words, so that a rounded width breaks no line anew.
                        .padding(.horizontal, -1)
                }
            }
            // The letters make room for the word at the end, whatever lies under them.
            .mask {
                Rectangle().overlay(alignment: .bottomTrailing) {
                    if cut {
                        HStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                            more.padding(.leading, 2).hidden().background(.black)
                        }
                        .fixedSize().blendMode(.destinationOut)
                    }
                }
                .compositingGroup()
            }
            .overlay(alignment: .bottomTrailing) {
                if cut {
                    Button(action: open) {
                        // Easier to hit than the word is large.
                        more.foregroundStyle(quiet).fixedSize().padding(12).contentShape(Rectangle()).padding(-12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .contentShape(Rectangle())
            // While all of it is seen, a tap belongs to what it stands in. Where somebody or a tag can be tapped, only the
            // word at the end opens the rest: a gesture over all of it took the tap away from them.
            .gesture(TapGesture().onEnded { open() }, including: cut && !tappable ? .all : .subviews)
            .onChange(of: text, initial: true) { if !long { whole = 0; cut = false } }
    }

    private func compare() {
        guard short > 0 else { return }
        let now = whole > short + 2
        if now != cut { cut = now }
    }
}

/// All of a caption, scrolling once it is higher than its room, with a word that folds it again.
struct WholeCaption: View {
    let text: String
    let whole: CGFloat
    let room: CGFloat
    let fold: () -> Void
    /// The word under it.
    static let foot: CGFloat = 32

    static func height(_ whole: CGFloat, room: CGFloat) -> CGFloat { min(whole + foot, room) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                MentionText(text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Button(action: fold) {
                    Text("mniej").fontWeight(.semibold).foregroundStyle(Color.textSecondary)
                        .frame(height: Self.foot).padding(.trailing, 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDisabled(whole + Self.foot <= room)
        .frame(height: Self.height(whole, room: room))
    }
}

/// A caption on a page that scrolls anyway: it opens where it stands.
struct OpeningCaption: View {
    let text: String
    let lines: Int
    @State private var open = false
    @State private var cut = false
    @State private var whole: CGFloat = 0

    var body: some View {
        if open {
            WholeCaption(text: text, whole: whole, room: .greatestFiniteMagnitude) { withAnimation(.snappy(duration: 0.25)) { open = false } }
        } else {
            CaptionText(text: text, lines: lines, cut: $cut, whole: $whole) { withAnimation(.snappy(duration: 0.25)) { open = true } }
        }
    }
}

/// How many letters are left, once there are not many of them; more than fit are not taken.
struct CaptionLimit: ViewModifier {
    @Binding var text: String

    func body(content: Content) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            content
            if text.count >= CaptionSize.near {
                Text(verbatim: "\(text.count) / \(CaptionSize.most)").font(.caption.monospacedDigit())
                    .foregroundStyle(text.count >= CaptionSize.most ? Color.brand : Color.textSecondary)
            }
        }
        .onChange(of: text) { _, now in if now.count > CaptionSize.most { text = String(now.prefix(CaptionSize.most)) } }
    }
}

#if DEBUG
extension ScreenTour {
    /// The words of a post on the pictures that show how a long caption looks.
    static func caption(_ words: String) -> String {
        guard screen?.contains("caption-long") == true else { return words }
        return "First \(Tags.markerString)roadtrip of the year. " + String(repeating: "We drove all night along the coast and stopped only for coffee. In the morning the road was empty, the sea was loud and nobody wanted to go home. ", count: 5)
            + "\n\nSame time next year?"
    }
}
#endif
