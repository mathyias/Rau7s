import SwiftUI
import ImageIO
import UIKit
import CoreImage
import FirebaseCore
import FirebaseAuth
import FirebaseStorage
import CryptoKit

extension Color {
    static let canvas = Color("PageBackground")
    static let surface = Color("InsetBackground")
}

struct Wordmark: View {
    var body: some View {
        Image("Wordmark").renderingMode(.template).resizable().scaledToFit().accessibilityLabel("Trendy")
    }
}

/// The sign of the app: the T whose right arm has climbed one step above the left.
struct TrendMark: View {
    var height: CGFloat = 24

    var body: some View {
        Image("TrendMark").renderingMode(.template).resizable().scaledToFit()
            .frame(width: height, height: height).accessibilityHidden(true)
    }
}

extension Font {
    /// Titles, names and numbers: the plain letters of the system, bold, never larger than they have to be.
    static func heading(_ size: CGFloat) -> Font { .system(size: size, weight: size < 16 ? .semibold : .bold) }
    /// Wide and heavy: only for words that somebody puts on a picture.
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy).width(.expanded) }
}

struct Avatar: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            // A person without a picture has a colour of their own, always the same one, so that a list of people is
            // not a list of identical dark circles.
            LinearGradient(colors: [color.opacity(0.95), color.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                .background(.black)
            if let url = store.avatar(person) {
                Photo(url: url, maxSide: max(160, size * 3))
            } else {
                Text(store.name(person).split(separator: " ").prefix(2).map { String($0.prefix(1)) }.joined().uppercased())
                    .font(.system(size: size * 0.37, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Self.shape(size))
        .accessibilityHidden(true)
    }

    /// People are circles, like the buttons.
    static func shape(_ size: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: size / 2, style: .circular) }

    private var color: Color {
        let sum = person.rawValue.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 9973 }
        return Color(hue: Double(sum % 12) / 12, saturation: 0.42, brightness: 0.58)
    }
}

enum MediaLoader {
    /// Downloaded bytes stay in memory per signed-in viewer, so paging back and forth is instant
    /// and a second account on the same device never sees the first one's files.
    private static let cache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()
    private static let flights = Flights()
    /// No file of a post is bigger than this (the Storage rules say the same).
    static let largest = 20 * 1024 * 1024

    /// Return bytes, never a public download token. Access to every private
    /// frame is evaluated by Storage Rules for the currently signed-in viewer.
    static func data(_ url: URL) async throws -> Data {
        try Task.checkCancellation()
        if url.isFileURL { return try Data(contentsOf: url) }
        #if DEBUG
        if ScreenTour.reel, url.lastPathComponent.hasPrefix("film_") { return try await ScreenTour.film() }
        #endif
        guard url.scheme == "gs", FirebaseApp.app() != nil,
              let viewer = Auth.auth().currentUser?.uid else { throw LibraryError.forbidden }
        let key = "\(viewer)|\(url.absoluteString)"
        if let hit = cache.object(forKey: key as NSString) { return hit as Data }
        // A file fetched earlier (this launch or an earlier one) is read from disk instead of the network.
        if let stored = Disk.read(key) {
            cache.setObject(stored as NSData, forKey: key as NSString, cost: stored.count)
            return stored
        }
        let bytes = try await flights.load(key) {
            // The throwing URL initializer also rejects a mismatched bucket.
            let reference = try Storage.storage().reference(for: url)
            return try await reference.data(maxSize: Int64(largest))
        }
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == viewer else { throw LibraryError.forbidden }
        cache.setObject(bytes as NSData, forKey: key as NSString, cost: bytes.count)
        Disk.write(bytes, key)
        return bytes
    }

    /// A picture ready to draw.
    static func image(_ url: URL, maxSide: CGFloat) async throws -> CGImage {
        let bytes = try await data(url)
        guard let image = await Task.detached(priority: .userInitiated, operation: {
            ImageDecoder.read(bytes, maxSide: maxSide)
        }).value else { throw LibraryError.incomplete }
        return image
    }

    /// Warm the cache for pages the viewer is about to reach. Only a few downloads run at once, so the
    /// photo on screen is never queued behind a pile of prefetches. Failures are ignored.
    static func prefetch(_ urls: [URL]) {
        for url in urls where !url.isFileURL {
            Task(priority: .utility) {
                await gate.enter()
                _ = try? await data(url)
                await gate.leave()
            }
        }
    }

    /// Forget everything stored on this device (after signing out or deleting the account).
    static func clearDisk() {
        cache.removeAllObjects()
        Disk.clear()
    }

    private static let gate = Gate(limit: 3)

    /// Downloaded photos kept in the caches folder, named by a hash of viewer and file. A second account
    /// uses other names, and signing out removes the folder.
    private enum Disk {
        static let folder: URL = {
            let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            let url = base.appendingPathComponent("media", isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            prune(url)
            return url
        }()

        static func path(_ key: String) -> URL {
            let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
            return folder.appendingPathComponent(digest)
        }

        static func read(_ key: String) -> Data? { try? Data(contentsOf: path(key)) }

        static func write(_ data: Data, _ key: String) {
            try? data.write(to: path(key), options: .atomic)
        }

        static func clear() {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        /// Files untouched for two weeks go.
        private static func prune(_ url: URL) {
            let cutoff = Date(timeIntervalSinceNow: -14 * 24 * 3600)
            let files = (try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for file in files {
                let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                if let date, date < cutoff { try? FileManager.default.removeItem(at: file) }
            }
        }
    }
}

/// Lets only a few prefetches run together.
private actor Gate {
    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func enter() async {
        if running < limit { running += 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func leave() {
        if waiting.isEmpty { running -= 1 }
        else { waiting.removeFirst().resume() }
    }
}

/// One download per file, however many views ask for it at once.
private actor Flights {
    private var tasks: [String: Task<Data, Error>] = [:]

    func load(_ key: String, _ work: @escaping @Sendable () async throws -> Data) async throws -> Data {
        if let running = tasks[key] { return try await running.value }
        let task = Task { try await work() }
        tasks[key] = task
        defer { tasks[key] = nil }
        return try await task.value
    }
}

/// A grey block with a soft highlight sweeping across it: what a picture or a line of text looks
/// like while it loads. Stays still when Reduce Motion is on.
struct Skeleton: View {
    var corner: CGFloat = 0
    @State private var sweep = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            Color.surface
                .overlay {
                    if !reduceMotion {
                        LinearGradient(colors: [.clear, Color.ink.opacity(0.08), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: proxy.size.width * 0.6)
                            .offset(x: sweep ? proxy.size.width : -proxy.size.width * 0.6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) { sweep = true }
        }
        .accessibilityHidden(true)
    }
}

/// The feed while the first posts arrive: the outline of posts, filled with moving bars.
struct FeedSkeleton: View {
    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            VStack(alignment: .leading, spacing: 12) {
                Skeleton().frame(width: width, height: max(1, min(width * 1.25, proxy.size.height - 112)))
                HStack(spacing: 9) {
                    Circle().fill(Color.ink.opacity(0.1)).frame(width: 36, height: 36)
                    Tile().fill(Color.ink.opacity(0.08)).frame(width: 110, height: 12)
                }
                .padding(.leading, 12)
                Tile().fill(Color.ink.opacity(0.1)).frame(width: width * 0.7, height: 14).padding(.leading, 14)
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wczytywanie postów")
    }
}

/// The room of the header stays as it is, so that nothing in the list moves when it goes or comes.
private struct HidingHeader<Header: View>: ViewModifier {
    @ViewBuilder let header: () -> Header
    @State private var hidden = false
    /// The furthest point since the last change. Nothing is drawn from it.
    @State private var turn = Turn()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private final class Turn { var y: CGFloat = 0 }

    func body(content: Content) -> some View {
        let list = content.softHeader {
            header()
                // The system's softness runs out at the lower end of the bar, where bare words stand: the colour of the
                // page keeps them apart from what goes under them, and fades out below them.
                .background {
                    VStack(spacing: 0) {
                        Color.canvas.opacity(0.84)
                        LinearGradient(colors: [.canvas.opacity(0.84), .canvas.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 18)
                    }
                    .padding(.bottom, -18).ignoresSafeArea(.container, edges: [.top, .horizontal])
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
                .opacity(hidden ? 0 : 1).offset(y: hidden && !reduceMotion ? -40 : 0)
                .allowsHitTesting(!hidden)
                .animation(.easeOut(duration: 0.25), value: hidden)
        }
        if #available(iOS 18.0, *) {
            list.onScrollGeometryChange(for: CGFloat.self) { geometry in
                let end = max(0, geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom - geometry.containerSize.height)
                return (min(end, geometry.contentOffset.y + geometry.contentInsets.top) / 8).rounded() * 8
            } action: { _, y in
                if y <= 60 { turn.y = max(0, y); if hidden { hidden = false } }
                else if hidden { turn.y = max(turn.y, y); if turn.y - y > 24 { hidden = false; turn.y = y } }
                else { turn.y = min(turn.y, y); if y - turn.y > 80 { hidden = true; turn.y = y } }
            }
        } else {
            list
        }
    }
}

/// Decoded pictures, so a page that was already shown appears at once instead of after a decode.
private final class DecodedImage { let image: CGImage; init(_ image: CGImage) { self.image = image } }
private let decodedCache: NSCache<NSString, DecodedImage> = {
    let cache = NSCache<NSString, DecodedImage>()
    cache.totalCostLimit = 160 * 1024 * 1024
    return cache
}()

/// The pictures shown last. The cache of the system is emptied whenever the app leaves the screen; these stay, so that
/// nothing on a page has to come again after a moment in another app or on another page.
@MainActor
private enum LastPictures {
    private static var rows: [(key: String, image: CGImage)] = []
    private static let watch = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                                                      object: nil, queue: .main) { _ in
        MainActor.assumeIsolated { rows.removeAll() }
    }

    static func image(_ key: String) -> CGImage? {
        rows.last { $0.key == key }?.image ?? decodedCache.object(forKey: key as NSString)?.image
    }

    static func keep(_ image: CGImage, _ key: String) {
        _ = watch
        rows.removeAll { $0.key == key }
        rows.append((key, image))
        var size = rows.reduce(0) { $0 + $1.image.bytesPerRow * $1.image.height }
        while size > 90 * 1024 * 1024, rows.count > 1 {
            let old = rows.removeFirst().image
            size -= old.bytesPerRow * old.height
        }
    }
}

/// How bright a picture is from its top down, in twelve steps, in the middle where the name of the feed goes over it.
enum PictureTone {
    static func rows(_ url: URL) async -> [CGFloat] {
        guard let data = try? await MediaLoader.data(url) else { return [] }
        return await Task.detached(priority: .utility) { measure(data) }.value
    }

    private static func measure(_ data: Data) -> [CGFloat] {
        guard let image = ImageDecoder.read(data, maxSide: 96),
              let middle = image.cropping(to: CGRect(x: image.width / 4, y: 0, width: max(1, image.width / 2), height: image.height)) else { return [] }
        var rows = [UInt8](repeating: 0, count: 12)
        let drawn = rows.withUnsafeMutableBytes { place -> Bool in
            guard let context = CGContext(data: place.baseAddress, width: 1, height: 12, bitsPerComponent: 8, bytesPerRow: 1,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(middle, in: CGRect(x: 0, y: 0, width: 1, height: 12))
            return true
        }
        return drawn ? rows.map { CGFloat($0) / 255 } : []
    }
}

struct Photo: View {
    let url: URL?
    var fill = true
    var maxSide: CGFloat = 2048
    /// A small file shown straight away while the full photo downloads.
    var preview: URL? = nil
    var onReady: ((URL, CGImage) -> Void)? = nil
    @State private var bitmap: CGImage?
    @State private var failed = false
}

private enum ImageDecoder {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func read(_ data: Data, maxSide: CGFloat) -> CGImage? {
        // ImageIO scales while it decodes, which is several times cheaper than decoding the whole picture first.
        if let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int,
           let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: min(Int(maxSide), max(width, height)),
            ]
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) { return image }
        }
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]),
              source.extent.width > 0, source.extent.height > 0 else { return nil }
        let ratio = min(1, maxSide / max(source.extent.width, source.extent.height))
        let image = source.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
        return context.createCGImage(image, from: image.extent)
    }
}

extension Photo {
    /// The picture of this address, when it was shown a moment ago.
    private var known: CGImage? {
        guard let url else { return nil }
        return LastPictures.image("\(Auth.auth().currentUser?.uid ?? "")|\(url.absoluteString)|\(Int(maxSide))")
    }

    var body: some View {
        (fill ? Color.surface : Color.clear).overlay {
            if bitmap == nil && !failed && fill {
                Skeleton()
            }
            if let bitmap {
                Image(decorative: bitmap, scale: 1).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark")
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityLabel("Nie udało się odczytać zdjęcia")
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .onDisappear { bitmap = nil }
        // Before the first frame is drawn, so that nothing flashes.
        .onAppear { if bitmap == nil, let known { bitmap = known } }
        .task(id: url) {
            failed = false
            if bitmap == nil || known == nil { bitmap = nil }
            guard let url else { failed = true; return }
            let viewer = Auth.auth().currentUser?.uid ?? ""
            let key = "\(viewer)|\(url.absoluteString)|\(Int(maxSide))" as NSString
            if let hit = LastPictures.image(key as String) {
                bitmap = hit
                LastPictures.keep(hit, key as String)
                onReady?(url, hit)
                return
            }
            do {
                // The full photo starts downloading right away; the preview, if any, is drawn as soon as it lands.
                async let fullBytes = MediaLoader.data(url)
                if let preview, preview != url, let small = try? await MediaLoader.data(preview),
                   let first = await Task.detached(priority: .userInitiated, operation: {
                       ImageDecoder.read(small, maxSide: 720)
                   }).value, bitmap == nil {
                    bitmap = first
                }
                let bytes = try await fullBytes
                let limit = maxSide
                let decoded = await Task.detached(priority: .userInitiated) {
                    ImageDecoder.read(bytes, maxSide: limit)
                }.value
                try Task.checkCancellation()
                guard let decoded else { failed = true; return }
                decodedCache.setObject(DecodedImage(decoded), forKey: key,
                                       cost: decoded.bytesPerRow * decoded.height)
                LastPictures.keep(decoded, key as String)
                bitmap = decoded
                onReady?(url, decoded)
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

struct SocialError: ViewModifier {
    @EnvironmentObject private var store: SocialStore
    func body(content: Content) -> some View {
        content.notice("Coś poszło nie tak", $store.problem)
    }
}

extension Color {
    /// A given like, in the colour of everything that counts.
    static let liked = brand
    /// The one accent, for primary actions, the first place, likes and tags: signal red. Everything
    /// else is black, white and the greys between them, so the colour on the screen comes from the pictures.
    static let brand = adaptive(dark: UIColor(red: 0.95, green: 0.27, blue: 0.08, alpha: 1),
                                light: UIColor(red: 0.88, green: 0.21, blue: 0.03, alpha: 1))
    /// The accent for words on a picture, light enough to be read there.
    static let brandOnPicture = Color(red: 1, green: 0.55, blue: 0.36)
    /// A tagged person stands out in green, apart from a tag of ours, which is in the accent colour.
    static let mention = adaptive(dark: UIColor(red: 0.30, green: 0.82, blue: 0.58, alpha: 1),
                                  light: UIColor(red: 0.04, green: 0.49, blue: 0.31, alpha: 1))
    /// Text and line tiers that follow the appearance: white on graphite, black on the light canvas.
    static let textPrimary = adaptive(dark: UIColor(white: 1, alpha: 0.97), light: UIColor(white: 0, alpha: 0.93))
    static let textSecondary = adaptive(dark: UIColor(white: 1, alpha: 0.70), light: UIColor(white: 0, alpha: 0.65))
    /// What an empty field asks for: quieter than what is typed, still easy to read.
    static let textHint = adaptive(dark: UIColor(white: 1, alpha: 0.60), light: UIColor(white: 0, alpha: 0.56))
    static let hairline = adaptive(dark: UIColor(white: 1, alpha: 0.13), light: UIColor(white: 0, alpha: 0.12))
    /// Pure ink for selected states and thin overlays: white in dark, black in light.
    static let ink = adaptive(dark: .white, light: .black)

    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

/// The one switch of the app: large words, the chosen one in full ink. Where they share a width, a bar glides under it.
struct GlassTabs<Value: Hashable>: View {
    struct Item: Identifiable {
        let value: Value
        let title: String
        var badge = 0
        var id: Value { value }
    }

    let items: [Item]
    let selected: Value?
    /// Every word takes an equal part of the width.
    var stretched = false
    let pick: (Value) -> Void
    @Namespace private var plate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: stretched ? 0 : 14) {
            ForEach(items) { item in
                let on = item.value == selected
                Button { withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { pick(item.value) } } label: {
                    HStack(spacing: 5) {
                        Text(LocalizedStringKey(item.title)).lineLimit(1)
                        if item.badge > 0 {
                            Text("\(item.badge)").font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color.brand, in: Capsule())
                        }
                    }
                    .font(.system(size: stretched ? 15 : 17, weight: on ? .bold : .medium)).minimumScaleFactor(0.7)
                    .foregroundStyle(on ? Color.textPrimary : Color.textSecondary)
                    .frame(maxWidth: stretched ? .infinity : nil, minHeight: 40)
                    .overlay(alignment: .bottom) {
                        if on, stretched {
                            Rectangle().fill(Color.brand).frame(height: 2).matchedGeometryEffect(id: "plate", in: plate)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

extension View {
    /// The system's Liquid Glass (iOS 26 and later). Older systems get a blurred material with a thin edge instead.
    /// `tint` colours the glass (a primary action); `interactive` makes it answer the finger the way system buttons do.
    @ViewBuilder func liquidGlass<S: InsettableShape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            let base = Glass.regular.tint(tint)
            self.glassEffect(interactive ? base.interactive() : base, in: shape)
        } else if let tint {
            self.background(tint, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay { shape.strokeBorder(Color.ink.opacity(0.14)).allowsHitTesting(false) }
        }
    }

    func glassPanel(radius: CGFloat = 22) -> some View {
        liquidGlass(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

}

/// A row that is moved sideways and never cuts what is in it: at either end a thing grows smaller by as much as it has run
/// over the edge, so that it always fits into the room that is left, and is gone when there is none. The scroll view takes
/// ShrinkingRow, each thing in it shrinksAtEnds.
struct ShrinkingRow: ViewModifier {
    static let space = "shrinking-row"
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.rowWidth, width)
            .coordinateSpace(.named(Self.space))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

private struct RowWidthKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    fileprivate(set) var rowWidth: CGFloat {
        get { self[RowWidthKey.self] }
        set { self[RowWidthKey.self] = newValue }
    }
}

private struct Shrinking: ViewModifier {
    @Environment(\.rowWidth) private var row

    func body(content: Content) -> some View {
        let row = row
        return content.visualEffect { thing, place in
            let spot = place.frame(in: .named("shrinking-row"))
            let left = max(0, -spot.minX), right = row > 0 ? max(0, spot.maxX - row) : 0
            let rest = max(0, 1 - max(left, right) / max(spot.width, 1))
            return thing
                .scaleEffect(max(rest, 0.01), anchor: left > 0 ? .trailing : .leading)
                .opacity(min(1, rest * 1.6))
        }
    }
}

extension View {
    func shrinksAtEnds() -> some View { modifier(Shrinking()) }
}

/// The shape of everything that floats: buttons, fields and notes. Round at the ends: a circle when it is as wide as it
/// is high, a capsule otherwise.
struct Tile: InsettableShape {
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: inset, dy: inset)
        return Capsule(style: .circular).path(in: box)
    }

    func inset(by amount: CGFloat) -> Tile { Tile(inset: inset + amount) }
}

/// A button of a page's bar, on a tile of glass of its own instead of the round one of the system.
struct BarTile<Content: View>: ToolbarContent {
    let placement: ToolbarItemPlacement
    @ViewBuilder let content: () -> Content

    @ToolbarContentBuilder var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: placement) { tile }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: placement) { tile }
        }
    }

    private var tile: some View {
        content().buttonStyle(BarTileStyle()).menuStyle(.button)
    }
}

struct BarTileStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 44)
            .liquidGlass(Tile())
            .contentShape(Tile())
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Hiding the round button of the system would also switch off the swipe from the edge, so it is allowed again.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}

/// A button that gives a little under the finger, in place of the touch response of interactive glass.
struct RailPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Glass shapes that sit close together share one sampling area, as the system asks for. Before iOS 26 it is a no-op.
struct GlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    init(spacing: CGFloat = 14, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

struct PrimaryButton: ButtonStyle {
    /// Takes the whole room it is given.
    var stretched = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(maxWidth: stretched ? .infinity : nil, minHeight: 44)
            .foregroundStyle(.white)
            .background(Color.brand.opacity(configuration.isPressed ? 0.75 : 1), in: Tile())
            .opacity(enabled ? 1 : 0.42)
    }
}

/// Secondary action: a quiet block next to the primary one.
struct SoftButton: ButtonStyle {
    var stretched = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(maxWidth: stretched ? .infinity : nil, minHeight: 44)
            .foregroundStyle(Color.primary)
            .background(Color.ink.opacity(configuration.isPressed ? 0.2 : 0.12), in: Tile())
            .opacity(enabled ? 1 : 0.42)
    }
}

/// The launch screen. The name builds itself letter by letter, and last of all the right arm of the T climbs its step:
/// somebody has just taken the first place. The picture is the real wordmark, cut into its letters, so the last frame is
/// exactly the logo.
struct LaunchMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var climbed = false
    private let width: CGFloat = 280

    private func part(_ span: ClosedRange<CGFloat>) -> some View {
        Image("Wordmark").renderingMode(.template).resizable().scaledToFit().frame(width: width)
            .mask(alignment: .leading) {
                Rectangle().frame(width: width * (span.upperBound - span.lowerBound)).offset(x: width * span.lowerBound)
            }
    }

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            ZStack {
                ForEach(LetterDot.spans.indices, id: \.self) { index in
                    let span = LetterDot.spans[index]
                    Group {
                        if index == 0 {
                            // The stem with its left arm, and the right arm by itself.
                            part(span.lowerBound...LetterDot.stem)
                            part(LetterDot.stem...span.upperBound)
                                // Without the soft edge of the stem below it, which would show as a red hair.
                                .mask(alignment: .top) { Rectangle().frame(height: width * 0.11) }
                                .offset(y: climbed ? 0 : width * 0.019)
                                .foregroundStyle(climbed ? Color.brand : Color.textPrimary)
                        } else {
                            part(span)
                        }
                    }
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown ? 0 : 26)
                    .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(Double(index) * 0.07), value: shown)
                }
            }
            .foregroundStyle(Color.textPrimary)
            .frame(width: width, height: width / 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Trendy")
            .accessibilityIdentifier("launch-mark")
        }
        .task {
            if reduceMotion { shown = true; climbed = true; return }
            shown = true
            try? await Task.sleep(for: .milliseconds(850))
            withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { climbed = true }
        }
    }
}

/// Signing out: the launch screen the other way round. The letters run back into the T one after another, and the T, alone
/// in the middle, takes its step down before the page to sign in on comes.
struct ClosingMark: View {
    let done: () async -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var closed = false
    @State private var alone = false
    @State private var stepped = false
    private let width: CGFloat = 280

    private func part(_ span: ClosedRange<CGFloat>) -> some View {
        Image("Wordmark").renderingMode(.template).resizable().scaledToFit().frame(width: width)
            .mask(alignment: .leading) {
                Rectangle().frame(width: width * (span.upperBound - span.lowerBound)).offset(x: width * span.lowerBound)
            }
    }

    var body: some View {
        let letter = LetterDot.spans[0], middle = (letter.lowerBound + letter.upperBound) / 2
        let last = LetterDot.spans.count - 1
        ZStack {
            Color.canvas.ignoresSafeArea()
            ZStack {
                ForEach(1...last, id: \.self) { index in
                    let span = LetterDot.spans[index]
                    part(span)
                        .mask(alignment: .leading) {
                            // Gone as soon as it is behind the T.
                            Rectangle().padding(.leading, closed ? width * (span.upperBound - 0.01) : 0)
                        }
                        .offset(x: closed ? -width * (span.lowerBound - middle) : 0)
                        .opacity(closed ? 0 : 1)
                        .animation(.easeIn(duration: 0.34).delay(Double(last - index) * 0.075), value: closed)
                }
                ZStack {
                    part(letter.lowerBound...LetterDot.stem)
                    part(LetterDot.stem...letter.upperBound)
                                // Without the soft edge of the stem below it, which would show as a red hair.
                                .mask(alignment: .top) { Rectangle().frame(height: width * 0.11) }
                        .offset(y: stepped ? width * 0.019 : 0)
                        .foregroundStyle(Color.brand)
                }
                .scaleEffect(alone ? 2.1 : 1, anchor: UnitPoint(x: middle, y: 0.5))
                .offset(x: alone ? width * (0.5 - middle) : 0)
            }
            .foregroundStyle(Color.textPrimary)
            .frame(width: width, height: width / 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Trendy")
        }
        .task {
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(620))
                closed = true
                try? await Task.sleep(for: .milliseconds(430))
                withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) { alone = true }
                try? await Task.sleep(for: .milliseconds(620))
                withAnimation(.spring(response: 0.3, dampingFraction: 0.45)) { stepped = true }
            }
            try? await Task.sleep(for: .milliseconds(560))
            await done()
        }
    }
}

/// Signing in: the T alone, large, in the middle; it takes its step up, moves aside, and the rest of the name comes out from
/// behind it. The way ClosingMark goes, backwards.
struct OpeningMark: View {
    let done: () async -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var here = false
    @State private var stepped = false
    @State private var open = false
    private let width: CGFloat = 280

    private func part(_ span: ClosedRange<CGFloat>) -> some View {
        Image("Wordmark").renderingMode(.template).resizable().scaledToFit().frame(width: width)
            .mask(alignment: .leading) {
                Rectangle().frame(width: width * (span.upperBound - span.lowerBound)).offset(x: width * span.lowerBound)
            }
    }

    var body: some View {
        let letter = LetterDot.spans[0], middle = (letter.lowerBound + letter.upperBound) / 2
        ZStack {
            Color.canvas.ignoresSafeArea()
            ZStack {
                ForEach(1..<LetterDot.spans.count, id: \.self) { index in
                    let span = LetterDot.spans[index]
                    part(span)
                        .offset(x: open ? 0 : -width * (span.lowerBound - middle))
                        .opacity(open ? 1 : 0)
                        .animation(.spring(response: 0.5, dampingFraction: 0.82).delay(Double(index) * 0.06), value: open)
                }
                ZStack {
                    part(letter.lowerBound...LetterDot.stem)
                    part(LetterDot.stem...letter.upperBound)
                                // Without the soft edge of the stem below it, which would show as a red hair.
                                .mask(alignment: .top) { Rectangle().frame(height: width * 0.11) }
                        .offset(y: stepped ? 0 : width * 0.019)
                        .foregroundStyle(Color.brand)
                }
                .scaleEffect(open ? 1 : here ? 2.1 : 1.2, anchor: UnitPoint(x: middle, y: 0.5))
                .offset(x: open ? 0 : width * (0.5 - middle))
                .opacity(here ? 1 : 0)
            }
            .foregroundStyle(Color.textPrimary)
            .frame(width: width, height: width / 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Trendy")
        }
        .task {
            if reduceMotion { here = true; stepped = true; open = true } else {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { here = true }
                try? await Task.sleep(for: .milliseconds(420))
                withAnimation(.spring(response: 0.32, dampingFraction: 0.45)) { stepped = true }
                try? await Task.sleep(for: .milliseconds(380))
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { open = true }
                try? await Task.sleep(for: .milliseconds(900))
            }
            await done()
        }
    }
}

/// True when the system keeps a control strip on the trailing edge (iPhone Duo folded or unfolded)
/// or the window is wide. Custom controls then stack in the trailing column so one thumb reaches them.
func prefersTrailingControls(_ insets: EdgeInsets, size: CGSize) -> Bool {
    insets.trailing >= 40 || (size.width > size.height && size.width >= 360)
}

/// The name of a page in its bar: large words at the leading edge, as the words over the feed, with nothing behind them.
struct PageTitle<Words: View>: ToolbarContent {
    @ViewBuilder let words: Words

    @ToolbarContentBuilder var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarLeading) { label }.sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .principal) { blank }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { label }
            ToolbarItem(placement: .principal) { blank }
        }
    }

    /// In place of the system's own title, which would say the same a second time. The page keeps it for the back button.
    private var blank: some View { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }

    private var label: some View {
        words.font(.heading(17)).lineLimit(1).foregroundStyle(Color.textPrimary)
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Every page names itself the same way, at the leading edge of the bar.
    func centeredTitle(_ title: LocalizedStringKey) -> some View {
        modifier(SoftEdge()).navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { PageTitle { Text(title) } }
    }

    /// The same for a title that is not translated, such as a person's name.
    func centeredTitle(verbatim title: String) -> some View {
        modifier(SoftEdge()).navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if !title.isEmpty { PageTitle { Text(verbatim: title) } } }
    }

    /// A bar of controls above a list (a search field, pills) that does not end in a hard edge: the list slides under
    /// the system's soft edge of glass (iOS 26 and later; before that it is a plain inset).
    @ViewBuilder func softHeader<Header: View>(@ViewBuilder _ header: () -> Header) -> some View {
        if #available(iOS 26.0, *) {
            self.modifier(SoftEdge()).safeAreaBar(edge: .top, spacing: 0) { header() }
        } else {
            self.safeAreaInset(edge: .top, spacing: 0) { header() }
        }
    }

    /// The same, but it goes out of the way while the list runs down and comes back as soon as it is moved up.
    func hidingHeader<Header: View>(@ViewBuilder _ header: @escaping () -> Header) -> some View {
        modifier(HidingHeader(header: header))
    }

    /// The same at the bottom, for a field to write in: what scrolls under it fades out instead of showing through.
    @ViewBuilder func softFooter<Footer: View>(@ViewBuilder _ footer: () -> Footer) -> some View {
        if #available(iOS 26.0, *) {
            self.modifier(SoftEdge()).safeAreaBar(edge: .bottom, spacing: 0) { footer() }
        } else {
            self.safeAreaInset(edge: .bottom, spacing: 0) { footer().background(Color.canvas) }
        }
    }
}


/// The sign of our tags: the T of the name.
struct TagMark: View {
    var height: CGFloat = 20

    var body: some View {
        Image("TrendMark").renderingMode(.template).resizable().scaledToFit()
            .frame(width: height, height: height).accessibilityHidden(true)
    }
}

/// How long ago something happened, counted in whole minutes so it changes rarely: "teraz", "5 minut temu",
/// "1 godzinę temu", "2 godziny temu"...
struct AgeText: View {
    let date: Date
    /// "5 min temu" instead of "5 minut temu", where there is little room.
    var short = false

    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(Self.label(date, now: context.date, short: short))
        }
    }

    static func label(_ date: Date, now: Date, short: Bool = false) -> String {
        if now.timeIntervalSince(date) < 60 { return String(localized: "teraz") }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = short ? .short : .full
        formatter.dateTimeStyle = .numeric
        return formatter.localizedString(for: date, relativeTo: now)
    }
}


/// The search field of the system: a flat rounded rectangle in the fill colour, magnifier, clear button.
struct SearchField: View {
    @Binding var text: String
    var prompt: LocalizedStringKey = "Szukaj"
    /// The tag search: the tag logo stands before the word typed.
    var tag = false
    var height: CGFloat = 36
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if tag {
                TagMark(height: 15).foregroundStyle(Color.brand)
            } else {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary)
            }
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Color.textHint))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textSecondary)
                        .frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Wyczyść wyszukiwanie")
            }
        }
        .padding(.leading, 13).padding(.trailing, text.isEmpty ? 13 : 3)
        .frame(minHeight: height)
        .liquidGlass(Tile())
        .tint(Color.ink)
    }
}

/// Wide screens: two flat segments side by side, a hairline between them. The person or the list on the left,
/// what belongs to it on the right. No rounded cards.
struct TwoSegments<Left: View, Right: View>: View {
    let leftWidth: CGFloat
    private let left: Left
    private let right: Right

    init(leftWidth: CGFloat, @ViewBuilder left: () -> Left, @ViewBuilder right: () -> Right) {
        self.leftWidth = leftWidth
        self.left = left()
        self.right = right()
    }

    var body: some View {
        HStack(spacing: 0) {
            left
                .frame(width: leftWidth)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Color.canvas)
            // As high as the shade of the left segment, which reaches under the bar.
            Rectangle().fill(Color.hairline).frame(width: 1)
                .ignoresSafeArea(.container, edges: .top)
            right
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }
}

/// The loader of the feed: a dot of system glass, and in it the letters of the name one at a time. Each comes in, goes,
/// and the next takes its place.
struct LetterDot: View {
    /// 0...5: T, R, E, N, D, Y.
    var index: Int
    var size: CGFloat = 46
    /// The glass can be tinted and can answer the finger (the tag button is such a dot).
    var tint: Color? = nil
    var interactive = false
    var ink: Color = .textPrimary
    var letterScale: CGFloat = 1
    /// False for a letter without the glass round it (inside a field that is glass already).
    var glass = true

    /// Where each letter lies in the picture of the name (0...1 of its width), cut where the gaps between them are.
    static let spans: [ClosedRange<CGFloat>] = [
        0.0...0.160, 0.160...0.329, 0.329...0.490, 0.490...0.670, 0.670...0.841, 0.841...1.0,
    ]
    /// Where the right arm of the T begins.
    static let stem: CGFloat = 0.0968
    static func after(_ index: Int) -> Int { (index + 1) % spans.count }

    var body: some View {
        let i = min(Self.spans.count - 1, max(0, index))
        ZStack {
            Letter(span: Self.spans[i], ink: ink)
                .scaleEffect(letterScale)
                .id(i)
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.35).combined(with: .opacity),
                    removal: .scale(scale: 1.7).combined(with: .opacity)
                ))
        }
        .frame(width: size, height: size)
        .modifier(DotGlass(on: glass, tint: tint, interactive: interactive))
        .animation(.spring(response: 0.34, dampingFraction: 0.7), value: i)
        .accessibilityHidden(true)
    }

    private struct DotGlass: ViewModifier {
        let on: Bool
        let tint: Color?
        let interactive: Bool

        @ViewBuilder func body(content: Content) -> some View {
            if on { content.liquidGlass(Tile(), tint: tint, interactive: interactive) } else { content }
        }
    }

    private struct Letter: View {
        let span: ClosedRange<CGFloat>
        let ink: Color
        private let width: CGFloat = 92

        var body: some View {
            let mid = (span.lowerBound + span.upperBound) / 2
            Image("Wordmark").renderingMode(.template).resizable().scaledToFit()
                .frame(width: width)
                .mask(alignment: .leading) {
                    Rectangle()
                        .frame(width: width * (span.upperBound - span.lowerBound))
                        .offset(x: width * span.lowerBound)
                }
                .offset(x: width * (0.5 - mid))
                .frame(width: 30, height: 30)
                .foregroundStyle(ink)
        }
    }
}
