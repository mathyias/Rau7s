import SwiftUI
import CoreImage

extension Color {
    static let ink = Color(red: 16/255, green: 17/255, blue: 22/255)
    static let panel = Color(red: 32/255, green: 33/255, blue: 40/255)
    static let paper = Color(red: 246/255, green: 245/255, blue: 238/255)
    static let lime = Color(red: 214/255, green: 250/255, blue: 97/255)
}

struct Wordmark: View {
    var body: some View {
        Image("Wordmark").resizable().scaledToFit().accessibilityLabel("RAU7S")
    }
}

struct Avatar: View {
    let person: Person
    var size: CGFloat = 40

    private var color: Color {
        switch person {
        case .leo: Color(red: 0.63, green: 0.75, blue: 1)
        case .max: Color(red: 1, green: 0.83, blue: 0.52)
        case .iga: Color(red: 1, green: 0.67, blue: 0.73)
        case .me: .lime
        }
    }

    var body: some View {
        Group {
            if person == .me {
                Image(systemName: "person.fill")
            } else {
                Text(person.name.split(separator: " ").compactMap { $0.first.map(String.init) }.joined())
                    .italic()
            }
        }
        .font(.system(size: size * 0.38, weight: .black, design: .rounded))
        .foregroundStyle(Color.ink)
        .frame(width: size, height: size)
        .background(color, in: Circle())
        .accessibilityHidden(true)
    }
}

struct Photo: View {
    let url: URL?
    var fill = true
    var maxSide: CGFloat = 2048
    @State private var bitmap: CGImage?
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
        Color.clear.overlay {
            if let bitmap {
                Image(decorative: bitmap, scale: 1).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .clipped()
        .task(id: url) {
            bitmap = nil
            guard let url else { return }
            let limit = maxSide
            let value = await Task.detached(priority: .userInitiated) {
                ImageDecoder.read(url, maxSide: limit)
            }.value
            if !Task.isCancelled { bitmap = value }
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
