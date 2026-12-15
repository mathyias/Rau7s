import SwiftUI
import CoreImage

extension Color {
    static let canvas = Color("PageBackground")
    static let surface = Color("InsetBackground")
}

struct Wordmark: View {
    var body: some View {
        Image("Wordmark").renderingMode(.template).resizable().scaledToFit().accessibilityLabel("RAU7S")
    }
}

struct Avatar: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Color.surface
            if let url = store.avatar(person) {
                Photo(url: url, maxSide: max(160, size * 3))
            } else {
                Text(store.name(person).split(separator: " ").prefix(2).map { String($0.prefix(1)) }.joined().uppercased())
                    .font(.system(size: size * 0.37, weight: .medium))
                    .foregroundStyle(Color.primary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}

struct Photo: View {
    let url: URL?
    var fill = true
    var maxSide: CGFloat = 2048
    @State private var bitmap: CGImage?
    @State private var failed = false
}

private enum ImageDecoder {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func read(_ url: URL, maxSide: CGFloat) -> CGImage? {
        guard let source = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else { return nil }
        let ratio = min(1, maxSide / max(source.extent.width, source.extent.height))
        let image = source.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
        return context.createCGImage(image, from: image.extent)
    }
}

extension Photo {
    var body: some View {
        (fill ? Color.surface : Color.clear).overlay {
            if let bitmap {
                Image(decorative: bitmap, scale: 1).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else if failed {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .clipped()
        .task(id: url) {
            failed = false
            bitmap = nil
            guard let url else { failed = true; return }
            let limit = maxSide
            let value = await Task.detached(priority: .userInitiated) {
                ImageDecoder.read(url, maxSide: limit)
            }.value
            if !Task.isCancelled { bitmap = value; failed = value == nil }
        }
    }
}

struct SocialError: ViewModifier {
    @EnvironmentObject private var store: SocialStore
    func body(content: Content) -> some View {
        content.alert("Biblioteka", isPresented: Binding(
            get: { store.problem != nil }, set: { if !$0 { store.problem = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.problem ?? "") }
    }
}
