import SwiftUI

struct Viewer: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    let post: Post
    let withFilm: Bool
    @State private var selected = 2
    private let labels = ["−2", "−1", "0", "+1", "+2"]

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(withFilm ? "RAULS" : post.author.handle)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                    if withFilm {
                        Label("Oryginały bez filtrów", systemImage: "lock.fill")
                            .font(.caption).foregroundStyle(Color.lime)
                    }
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                        .background(Color.panel, in: Circle())
                }
                .accessibilityLabel("Zamknij")
            }.padding(.horizontal, 20)
            if withFilm {
                let frames = store.film(post)
                if frames.count == labels.count {
                    ZoomPhoto(url: frames[selected])
                        .id(selected)
                        .accessibilityLabel("Klatka \(labels[selected])")
                    strip(frames)
                } else {
                    ContentUnavailableView("Klisza niedostępna", systemImage: "lock")
                }
            } else {
                ZoomPhoto(url: store.photo(post)).accessibilityLabel("Opublikowane zdjęcie")
            }
            Text("Stuknij dwukrotnie lub rozsuń palce, aby powiększyć.")
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).padding(.horizontal)
        }
        .padding(.vertical, 18)
        .foregroundStyle(Color.paper)
        .buttonStyle(.plain)
        .background(Color.ink)
    }

    private func strip(_ frames: [URL]) -> some View {
        VStack(spacing: 9) {
            sprockets
            HStack(spacing: 6) {
                ForEach(frames.indices, id: \.self) { i in
                    let current = selected == i
                    Button { selected = i } label: {
                        VStack(spacing: 6) {
                            Photo(url: frames[i], maxSide: 250)
                                .aspectRatio(4/5, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 4)
                                        .strokeBorder(current ? Color.lime : .clear, lineWidth: 2)
                                }
                            Text(labels[i])
                                .font(.system(.caption, design: .monospaced, weight: .bold))
                                .foregroundStyle(current ? Color.lime : Color.paper)
                        }
                    }
                    .accessibilityLabel("Klatka \(labels[i])")
                    .accessibilityAddTraits(current ? .isSelected : [])
                }
            }
            sprockets
        }
        .padding(10).background(Color.black).padding(.horizontal, 10)
    }

    private var sprockets: some View {
        HStack(spacing: 6) {
            ForEach(0..<20, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 1.5).fill(Color.paper.opacity(0.35)).frame(height: 7)
            }
        }.accessibilityHidden(true)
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
