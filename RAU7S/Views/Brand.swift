import SwiftUI
import CoreImage
import FirebaseCore
import FirebaseAuth
import FirebaseStorage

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

enum MediaLoader {
    /// Return bytes, never a public download token. Access to every private
    /// frame is evaluated by Storage Rules for the currently signed-in viewer.
    static func data(_ url: URL) async throws -> Data {
        try Task.checkCancellation()
        if url.isFileURL { return try Data(contentsOf: url) }
        guard url.scheme == "gs", FirebaseApp.app() != nil,
              let viewer = Auth.auth().currentUser?.uid else { throw LibraryError.forbidden }
        // The throwing URL initializer also rejects a mismatched bucket.
        let reference = try Storage.storage().reference(for: url)
        let bytes = try await reference.data(maxSize: 12 * 1024 * 1024)
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == viewer else { throw LibraryError.forbidden }
        return bytes
    }
}

struct Photo: View {
    let url: URL?
    var fill = true
    var maxSide: CGFloat = 2048
    var onReady: ((URL, CGImage) -> Void)? = nil
    @State private var bitmap: CGImage?
    @State private var failed = false
}

private enum ImageDecoder {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func read(_ data: Data, maxSide: CGFloat) -> CGImage? {
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]),
              source.extent.width > 0, source.extent.height > 0 else { return nil }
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
                Image(systemName: "photo.badge.exclamationmark")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Nie udało się odczytać zdjęcia")
            } else if url?.scheme == "gs" {
                ProgressView().controlSize(.small)
            }
        }
        .clipped()
        .onDisappear { bitmap = nil }
        .task(id: url) {
            failed = false
            bitmap = nil
            guard let url else { failed = true; return }
            do {
                let bytes = try await MediaLoader.data(url)
                let limit = maxSide
                let decoded = await Task.detached(priority: .userInitiated) {
                    ImageDecoder.read(bytes, maxSide: limit)
                }.value
                try Task.checkCancellation()
                guard let decoded else { failed = true; return }
                bitmap = decoded
                onReady?(url, decoded)
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

// Reuse the public photo already displayed in this post. Sharing an Image
// avoids both a second download and exporting a Firebase Storage URL.
struct PhotoShareButton: View {
    let url: URL
    let rendered: (url: URL, image: Image)?

    var body: some View {
        if let rendered, rendered.url == url,
           (url.isFileURL || url.lastPathComponent.hasPrefix("public_")) &&
           !url.lastPathComponent.hasPrefix("frame") {
            ShareLink(item: rendered.image, preview: SharePreview("Zdjęcie RAU7S", image: rendered.image)) {
                shareIcon
            }
        } else {
            Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
        }
    }

    private var shareIcon: some View {
        Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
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
