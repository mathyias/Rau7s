import ImageIO
import SwiftUI
import UIKit

/// A GIF in a message or a comment, moving, from where KLIPY keeps it.
struct GifView: View {
    let gif: Gif
    var fills = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var data: Data?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let data {
                MovingPicture(data: data, still: reduceMotion, fills: fills)
            } else if failed {
                Button { failed = false } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(Color.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Spróbuj ponownie")
            } else {
                Color.ink.opacity(0.08)
            }
        }
        .task(id: failed) {
            guard data == nil, !failed else { return }
            do { data = try await Klipy.file(gif) } catch { if !Task.isCancelled { failed = true } }
        }
        .accessibilityElement(children: failed ? .contain : .ignore)
        .accessibilityLabel(Text(verbatim: "GIF, " + gif.slug.replacingOccurrences(of: "-", with: " ")))
    }
}

/// As big as fits into a conversation.
struct SentGif: View {
    let gif: Gif
    var widest: CGFloat = 220

    var body: some View {
        let ratio = min(2.2, max(0.6, CGFloat(gif.width) / CGFloat(max(1, gif.height))))
        let width = min(widest, 240 * ratio)
        GifView(gif: gif)
            .frame(width: width, height: width / ratio)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct MovingPicture: UIViewRepresentable {
    let data: Data
    let still: Bool
    let fills: Bool

    func makeUIView(context: Context) -> GifCanvas {
        let view = GifCanvas()
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ view: GifCanvas, context: Context) {
        view.contentMode = fills ? .scaleAspectFill : .scaleAspectFit
        view.show(data, still: still)
    }

    static func dismantleUIView(_ view: GifCanvas, coordinator: ()) { view.rest() }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: GifCanvas, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

/// Plays a GIF frame by frame while it is on the screen, without keeping all of its frames.
private final class GifCanvas: UIImageView {
    private final class Run { var over = false }
    private var run: Run?
    private var data: Data?
    private var still = false

    func show(_ data: Data, still: Bool) {
        guard data != self.data || still != self.still else { return }
        self.data = data
        self.still = still
        rest()
        play()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { rest() } else { play() }
    }

    func rest() {
        run?.over = true
        run = nil
    }

    private func play() {
        guard window != nil, run == nil, let data else { return }
        let mine = Run(), once = still
        run = mine
        _ = CGAnimateImageDataWithBlock(data as CFData, nil) { [weak self] _, frame, stop in
            guard !mine.over, let self else { stop.pointee = true; return }
            self.image = UIImage(cgImage: frame)
            if once { stop.pointee = true }
        }
    }
}

/// The small button of a text field that opens the GIFs.
struct GifButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: "GIF").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.textSecondary)
                .frame(width: 32, height: 22)
                .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.textSecondary, lineWidth: 1.5) }
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dodaj GIF")
    }
}

/// The window with the GIFs: what is popular, or what was looked for.
struct GifPicker: View {
    @ObservedObject private var clock = ClockColumn.shared
    @Environment(\.dismiss) private var dismiss
    @State private var kind = Klipy.Kind.gifs
    @State private var words = ""
    @State private var found: [Gif]?
    @State private var page = 1
    @State private var more = false
    @State private var failed = false
    @State private var attempt = 0
    let pick: (Gif) -> Void

    private struct Asked: Equatable {
        let kind: Klipy.Kind
        let words: String
        let attempt: Int
    }

    private var asked: Asked { Asked(kind: kind, words: words.trimmingCharacters(in: .whitespacesAndNewlines), attempt: attempt) }

    var body: some View {
        VStack(spacing: 10) {
            SheetHead(title: Text(verbatim: "GIF"), symbol: "xmark", label: "Zamknij", close: { dismiss() }) {
                HStack(spacing: 6) {
                    tab("GIF-y", .gifs)
                    tab("Naklejki", .stickers)
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary)
                // KLIPY asks for exactly these words, in every language.
                TextField(text: $words, prompt: Text(verbatim: "Search KLIPY").foregroundStyle(Color.textHint)) { Text(verbatim: "Search KLIPY") }
                    .autocorrectionDisabled().submitLabel(.search)
                if !words.isEmpty {
                    Button { words = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(Color.textSecondary).accessibilityLabel("Wyczyść")
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 14).frame(height: 40)
            .background(Color.ink.opacity(0.08), in: Capsule())
            .padding(.horizontal, 16)
            if failed {
                VStack(spacing: 10) {
                    Text("Nie udało się wczytać GIF-ów. Spróbuj za chwilę.")
                        .font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                    Button("Spróbuj ponownie") { attempt += 1 }.font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 24).frame(maxHeight: .infinity)
            } else if let found {
                if found.isEmpty {
                    Text("Nic nie znaleziono.").font(.subheadline).foregroundStyle(Color.textSecondary).frame(maxHeight: .infinity)
                } else {
                    grid(found)
                }
            } else {
                TrendyLoader(size: 30).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(Color.textPrimary)
        .presentationDetents([OptionSheet.tall])
        .task(id: asked) { await look() }
    }

    private func grid(_ found: [Gif]) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], spacing: 6) {
                    ForEach(Array(found.enumerated()), id: \.offset) { _, gif in
                        Button {
                            Klipy.sent(gif, words: asked.words)
                            pick(gif)
                            dismiss()
                        } label: {
                            Color.clear.aspectRatio(1, contentMode: .fit)
                                .overlay { GifView(gif: gif, fills: !gif.sticker).allowsHitTesting(false) }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                if more { LoadsMore { await next() } }
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            // On ground of its own: over the pictures it could not be read.
            Text(verbatim: "Powered by KLIPY").font(.caption2.weight(.medium)).foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity).padding(.top, 6).padding(.bottom, 8)
        }
    }

    private func tab(_ name: LocalizedStringKey, _ value: Klipy.Kind) -> some View {
        Button { kind = value } label: {
            Text(name).font(.footnote.weight(.semibold))
                .foregroundStyle(kind == value ? Color.canvas : Color.textPrimary)
                .padding(.horizontal, 12).frame(height: 32)
                .background(kind == value ? Color.ink : Color.ink.opacity(0.08), in: Capsule())
                .frame(height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(kind == value ? .isSelected : [])
    }

    private func look() async {
        let now = asked
        failed = false
        found = nil
        // Not for every letter: only once somebody has stopped writing.
        if !now.words.isEmpty { try? await Task.sleep(for: .milliseconds(500)) }
        guard !Task.isCancelled else { return }
        do {
            let answer = try await Klipy.find(now.kind, now.words, page: 1)
            guard !Task.isCancelled else { return }
            page = 1
            more = answer.more
            found = answer.gifs
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func next() async {
        let now = asked
        guard more, let answer = try? await Klipy.find(now.kind, now.words, page: page + 1) else { more = false; return }
        guard !Task.isCancelled, now == asked else { return }
        page += 1
        more = answer.more && !answer.gifs.isEmpty
        found?.append(contentsOf: answer.gifs)
    }
}
