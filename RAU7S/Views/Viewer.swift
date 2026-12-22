import SwiftUI

struct FrameStrip: View {
    let frames: [URL]
    let selected: Int?
    var published: URL? = nil
    /// A short text for the corner of a frame, e.g. the stamps left on it.
    var badge: (Int) -> String? = { _ in nil }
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
                        .overlay(alignment: .topTrailing) {
                            if i >= 0, let text = badge(i) {
                                Text(text)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(.black.opacity(0.55), in: Capsule())
                                    .padding(4)
                            }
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
    @State private var stamps: [FrameStamp] = []
    @State private var stopWatching: (() -> Void)?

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
                            Text(isFrame ? "RAULS" : store.nick(post.author))
                                .font(.headline).lineLimit(1)
                            Spacer()
                            if !side { closeButton }
                        }
                        .padding(.horizontal, 16)
                        // Changing access must immediately discard the old image and zoom.
                        ZoomPhoto(url: source, swipe: showFrames && frames.count == 4 ? { step(by: $0) } : nil)
                            .id(source)
                            .sensoryFeedback(.selection, trigger: selected)
                            .accessibilityLabel(isFrame ? LocalizedStringKey("Oryginalna klatka") : LocalizedStringKey("Opublikowane zdjęcie"))
                        if showFrames && frames.count == 4 {
                            if isFrame, let slot = FrameSlot(index: selected) {
                                StampBar(slot: slot, stamps: stamps, me: store.viewer) { value in
                                    store.setStamp(value, on: slot, post: id)
                                }
                            }
                            FrameStrip(frames: frames, selected: isFrame ? selected : -1,
                                       published: store.photo(post), badge: { index in
                                guard let slot = FrameSlot(index: index) else { return nil }
                                let here = stamps.filter { $0.slot == slot }
                                guard let top = Stamp.allCases.max(by: { a, b in
                                    here.filter { $0.stamp == a }.count < here.filter { $0.stamp == b }.count
                                }), !here.isEmpty else { return nil }
                                return "\(top.symbol) \(here.count)"
                            }) { selected = $0 }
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
        .onAppear {
            guard showFrames, stopWatching == nil else { return }
            stopWatching = store.watchStamps(on: id) { stamps = $0 }
        }
        .onDisappear {
            stopWatching?()
            stopWatching = nil
        }
    }

    /// Through the moment in the order it happened: −2, −1, the photo, +1, +2.
    private func step(by delta: Int) {
        let order = [0, 1, -1, 2, 3]
        let place = (order.firstIndex(of: selected) ?? 2) + delta
        guard order.indices.contains(place) else { return }
        selected = order[place]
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
    /// A swipe across a picture that is not enlarged: 1 goes on in time, -1 goes back.
    var swipe: ((Int) -> Void)?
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
                    .onEnded { value in
                        let move = value.translation
                        if scale == 1, let swipe, abs(move.width) > 50, abs(move.width) > abs(move.height) * 1.5 {
                            swipe(move.width < 0 ? 1 : -1)
                        } else {
                            position = bounded(move, at: scale, in: size)
                        }
                    })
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

/// The fixed stamps for one frame: one tap sets yours, another takes it back; the counts are everyone's.
private struct StampBar: View {
    let slot: FrameSlot
    let stamps: [FrameStamp]
    let me: Person
    let choose: (Stamp?) -> Void

    var body: some View {
        let here = stamps.filter { $0.slot == slot }
        let mine = here.first { $0.author == me }?.stamp
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Stamp.allCases) { item in
                    let count = here.filter { $0.stamp == item }.count
                    let on = mine == item
                    Button { choose(on ? nil : item) } label: {
                        HStack(spacing: 5) {
                            Text(item.symbol).font(.title3)
                            if count > 0 {
                                Text("\(count)").font(.footnote.weight(.semibold).monospacedDigit())
                            }
                        }
                        .foregroundStyle(on ? Color.canvas : Color.textPrimary)
                        .padding(.horizontal, 12).frame(minHeight: 40)
                        .glassChip(selected: on)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityValue("\(count)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
    }
}
