import SwiftUI

struct FrameStrip: View {
    let frames: [URL]
    let selected: Int?
    var published: URL? = nil
    let choose: (Int) -> Void
    private let labels = ["−2", "−1", "+1", "+2"]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(published == nil ? [0, 1, 2, 3] : [0, 1, -1, 2, 3], id: \.self) { i in
                let label = i == -1 ? "0" : labels[i]
                Button { choose(i) } label: {
                    Photo(url: i == -1 ? published : frames[i], maxSide: 350)
                        .aspectRatio(1, contentMode: .fit)
                        .overlay(alignment: .bottomLeading) {
                            Text(label)
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 3)
                                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
                                .padding(5)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .overlay {
                            if selected == i {
                                RoundedRectangle(cornerRadius: 7).strokeBorder(.white, lineWidth: 2)
                            }
                        }
                        .contentShape(Rectangle())
                        .opacity(selected == nil || selected == i ? 1 : 0.62)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Klatka \(label)")
                .accessibilityAddTraits(selected == i ? .isSelected : [])
            }
        }
        .frame(maxWidth: 420)
    }
}

struct Viewer: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    let id: String
    let showFrames: Bool
    @State private var selected: Int

    init(id: String, initialFrame: Int, showFrames: Bool = false) {
        self.id = id
        self.showFrames = showFrames
        _selected = State(initialValue: initialFrame)
    }

    var body: some View {
        Group {
            if let post = store.library.post(id) {
                let frames = store.film(post)
                let isFrame = frames.indices.contains(selected)
                let source = isFrame ? frames[selected] : store.photo(post)
                GeometryReader { proxy in
                    let side = prefersTrailingControls(proxy.safeAreaInsets, size: proxy.size)
                    VStack(spacing: 8) {
                        HStack {
                            Text(isFrame ? "RAULS" : store.handle(post.author))
                                .font(.headline).lineLimit(1)
                            Spacer()
                            if !side { closeButton }
                        }
                        .padding(.horizontal, 16)
                        // Changing access must immediately discard the old image and zoom.
                        ZoomPhoto(url: source)
                            .id(source)
                            .accessibilityLabel(isFrame ? LocalizedStringKey("Oryginalna klatka") : LocalizedStringKey("Opublikowane zdjęcie"))
                        if showFrames && frames.count == 4 {
                            FrameStrip(frames: frames, selected: isFrame ? selected : -1,
                                       published: store.photo(post)) { selected = $0 }
                                .frame(width: max(0, min(proxy.size.width - 30, proxy.size.height * 0.85, 390)))
                        }
                    }
                    .padding(.vertical, 10)
                    .padding(.trailing, side ? 64 : 0)
                    .overlay(alignment: .bottomTrailing) {
                        if side { closeButton.padding(.bottom, 12).padding(.trailing, 8) }
                    }
                }
            } else {
                Button("Zamknij") { dismiss() }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .preferredColorScheme(.dark)
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").frame(width: 44, height: 44)
                .background(.thinMaterial, in: Circle())
        }
        .accessibilityLabel("Zamknij")
    }
}

private struct ZoomPhoto: View {
    let url: URL?
    @State private var scale: CGFloat = 1
    @State private var position: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var pan: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            let zoom = clamp(scale * pinch)
            let size = proxy.size
            Photo(url: url, fill: false)
                .scaleEffect(zoom)
                .offset(bounded(pan, at: zoom, in: size))
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(MagnifyGesture()
                    .updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { value in
                        scale = clamp(scale * value.magnification)
                        position = bounded(.zero, at: scale, in: size)
                    })
                .simultaneousGesture(DragGesture()
                    .updating($pan) { value, state, _ in state = value.translation }
                    .onEnded { value in position = bounded(value.translation, at: scale, in: size) })
                .onTapGesture(count: 2) {
                    withAnimation(.snappy) {
                        scale = scale > 1 ? 1 : 2.5
                        position = .zero
                    }
                }
        }
    }

    private func clamp(_ value: CGFloat) -> CGFloat { min(max(1, value), 5) }

    private func bounded(_ delta: CGSize, at zoom: CGFloat, in size: CGSize) -> CGSize {
        let x = size.width * (zoom - 1) / 2
        let y = size.height * (zoom - 1) / 2
        return CGSize(width: min(x, max(-x, position.width + delta.width)),
                      height: min(y, max(-y, position.height + delta.height)))
    }

}
