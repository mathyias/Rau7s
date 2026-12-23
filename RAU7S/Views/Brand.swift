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
        Image("Wordmark").renderingMode(.template).resizable().scaledToFit().accessibilityLabel("RAULS")
    }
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
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
        .accessibilityHidden(true)
    }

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
        if ScreenTour.screen == "film-feed", url.lastPathComponent.hasPrefix("film_") { return try await ScreenTour.film() }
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

/// The feed while the first posts arrive: the shape of a post card, filled with moving bars.
struct FeedSkeleton: View {
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Skeleton(corner: 26)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Circle().fill(Color.ink.opacity(0.08)).frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().fill(Color.ink.opacity(0.1)).frame(width: 120, height: 12)
                        Capsule().fill(Color.ink.opacity(0.07)).frame(width: 80, height: 10)
                    }
                    Spacer()
                }
                Spacer()
                Capsule().fill(Color.ink.opacity(0.1)).frame(maxWidth: 240).frame(height: 14)
                Capsule().fill(Color.ink.opacity(0.07)).frame(maxWidth: 170).frame(height: 14)
            }
            .padding(18)
        }
        .padding(10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wczytywanie postów")
    }
}

/// Decoded pictures, so a page that was already shown appears at once instead of after a decode.
private final class DecodedImage { let image: CGImage; init(_ image: CGImage) { self.image = image } }
private let decodedCache: NSCache<NSString, DecodedImage> = {
    let cache = NSCache<NSString, DecodedImage>()
    cache.totalCostLimit = 160 * 1024 * 1024
    return cache
}()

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
    var body: some View {
        (fill ? Color.surface : Color.clear).overlay {
            if bitmap == nil && !failed && fill {
                Skeleton()
            }
            if let bitmap {
                Image(decorative: bitmap, scale: 1).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Nie udało się odczytać zdjęcia")
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .onDisappear { bitmap = nil }
        .task(id: url) {
            failed = false
            bitmap = nil
            guard let url else { failed = true; return }
            let viewer = Auth.auth().currentUser?.uid ?? ""
            let key = "\(viewer)|\(url.absoluteString)|\(Int(maxSide))" as NSString
            if let hit = decodedCache.object(forKey: key) {
                bitmap = hit.image
                onReady?(url, hit.image)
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
            ShareLink(item: rendered.image, preview: SharePreview("Zdjęcie RAULS", image: rendered.image)) {
                shareIcon
            }
        } else if rendered == nil {
            // The picture is still being drawn: the button stands there already, dimmed.
            shareIcon.opacity(0.4)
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
        content.alert("Coś poszło nie tak", isPresented: Binding(
            get: { store.problem != nil }, set: { if !$0 { store.problem = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.problem ?? "") }
    }
}

extension Color {
    /// A given like, everywhere the same red.
    static let liked = Color(red: 0.85, green: 0.25, blue: 0.29)
    /// The one accent: a plain blue for primary actions and links. Everything else stays neutral.
    static let brand = Color(red: 0.0, green: 0.58, blue: 0.96)
    /// A tagged person stands out in green, apart from a tag of ours, which is in the accent blue.
    static let mention = Color(red: 0.25, green: 0.78, blue: 0.55)
    /// Text and line tiers that follow the appearance: white on graphite, black on the light canvas.
    static let textPrimary = adaptive(dark: UIColor(white: 1, alpha: 0.94), light: UIColor(white: 0, alpha: 0.90))
    static let textSecondary = adaptive(dark: UIColor(white: 1, alpha: 0.62), light: UIColor(white: 0, alpha: 0.58))
    static let hairline = adaptive(dark: UIColor(white: 1, alpha: 0.13), light: UIColor(white: 0, alpha: 0.12))
    /// Pure ink for selected states and thin overlays: white in dark, black in light.
    static let ink = adaptive(dark: .white, light: .black)

    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

struct NightBackdrop: View {
    /// A wash in the colours of the picture on screen. The feed passes one; every other screen stays plain.
    var tint: Color? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Color.canvas
            .overlay {
                RadialGradient(colors: [scheme == .dark ? Color(red: 0.20, green: 0.22, blue: 0.19).opacity(0.5) : Color.brand.opacity(0.07), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 560)
            }
            .overlay {
                // The colour itself changes with the post, the fade shape never does.
                Rectangle()
                    .fill((tint ?? .clear).opacity(scheme == .dark ? 1 : 0.32))
                    .mask(LinearGradient(colors: [.black.opacity(0.95), .black.opacity(0.55), .clear],
                                         startPoint: .top, endPoint: .bottom))
                    .animation(.easeInOut(duration: 0.6), value: tint)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

/// The main colour of a picture, darkened so white text stays readable on top of it.
enum Tint {
    static func wash(from image: CGImage) -> Color? {
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drew = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drew else { return nil }
        var r = 0.0, g = 0.0, b = 0.0
        for index in 0..<(side * side) {
            r += Double(pixels[index * 4])
            g += Double(pixels[index * 4 + 1])
            b += Double(pixels[index * 4 + 2])
        }
        let total = Double(side * side) * 255
        r /= total; g /= total; b /= total
        let high = max(r, g, b), low = min(r, g, b), delta = high - low
        var hue = 0.0
        if delta > 0 {
            if high == r { hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if high == g { hue = (b - r) / delta + 2 }
            else { hue = (r - g) / delta + 4 }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        let saturation = high == 0 ? 0 : delta / high
        return Color(hue: hue, saturation: min(0.75, saturation * 1.25), brightness: 0.36)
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

    /// A filter pill: the chosen one is solid ink, the others are glass.
    @ViewBuilder func glassChip(selected: Bool) -> some View {
        if selected {
            background(Color.textPrimary, in: Capsule())
        } else {
            liquidGlass(Capsule(), interactive: true)
        }
    }
}

/// A glass look that costs next to nothing: a translucent dark fill with a soft light on top and a thin bright
/// edge, and no blur and no sampling of what lies behind. For the buttons that every page of the feed carries;
/// the real Liquid Glass on several pages at once slowed the swipe.
private struct LightGlass<S: InsettableShape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(Color.black.opacity(0.28))
                    .overlay { shape.fill(LinearGradient(colors: [Color.white.opacity(0.2), Color.white.opacity(0.04)],
                                                         startPoint: .top, endPoint: .bottom)) }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0.1)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
    }
}

/// A button that gives a little under the finger, in place of the touch response of interactive glass.
struct RailPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    func lightGlass<S: InsettableShape>(_ shape: S) -> some View { modifier(LightGlass(shape: shape)) }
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
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .foregroundStyle(.white)
            .liquidGlass(Capsule(), tint: Color.brand, interactive: true)
            .opacity(enabled ? 1 : 0.42)
    }
}

/// Secondary action: a quiet surface capsule next to the primary one.
struct SoftButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .foregroundStyle(Color.primary)
            .liquidGlass(Capsule(), interactive: true)
            .opacity(enabled ? 1 : 0.42)
    }
}

/// Opening screen. The logo stands exactly where the system launch image put it, so nothing jumps;
/// then a soft light passes over the letters and a thin line fills while the session is restored.
/// The launch screen. The wordmark builds itself letter by letter; the 7 first stands there as an L and then
/// turns over into the 7 (in the logo the 7 is an L turned half a circle). The picture is the real wordmark,
/// cut into its letters, so the last frame is exactly the logo.
struct LaunchMark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lettersIn = false
    @State private var sevenIn = false
    @State private var turned = false
    @State private var settled = false

    // Column ranges of the letters inside Wordmark.png (1600 pt wide): R, A+U, 7, S.
    private let width: CGFloat = 300
    private let r: ClosedRange<CGFloat> = 0.0...0.2037
    private let au: ClosedRange<CGFloat> = 0.2037...0.6250
    private let seven: ClosedRange<CGFloat> = 0.6250...0.7937
    private let s: ClosedRange<CGFloat> = 0.7937...1.0
    private var sevenCenter: CGFloat { 1134 / 1600 }

    private func letters(_ range: ClosedRange<CGFloat>) -> some View {
        Image("Wordmark").renderingMode(.template).resizable().scaledToFit()
            .frame(width: width)
            .mask(alignment: .leading) {
                Rectangle()
                    .frame(width: width * (range.upperBound - range.lowerBound))
                    .offset(x: width * range.lowerBound)
            }
    }

    private func rise(_ delay: Double) -> Animation { .spring(response: 0.7, dampingFraction: 0.78).delay(delay) }

    /// One letter of the name: it climbs in from below out of a blur, one after the other.
    private func letter(_ range: ClosedRange<CGFloat>, delay: Double) -> some View {
        letters(range)
            .opacity(lettersIn ? 1 : 0)
            .offset(y: lettersIn ? 0 : 22)
            .animation(rise(delay), value: lettersIn)
    }

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            logo
                .foregroundStyle(Color.textPrimary)
                // One flattened layer: the letters move as a picture instead of being redrawn every frame.
                .compositingGroup()
                // Once the L has become the 7 the whole mark breathes out and settles, tracking tightening a little.
                .scaleEffect(x: settled ? 1 : 1.07, y: settled ? 1 : 1.07)
                .animation(.spring(response: 0.9, dampingFraction: 0.62), value: settled)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("RAULS")
                .accessibilityIdentifier("launch-mark")
        }
        .task {
            if reduceMotion {
                lettersIn = true; sevenIn = true; turned = true; settled = true
                return
            }
            // R, A, U, S climb in, then the L falls in upside down and turns into the 7.
            lettersIn = true
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { sevenIn = true }
            try? await Task.sleep(for: .milliseconds(650))
            withAnimation(.spring(response: 0.85, dampingFraction: 0.55)) { turned = true }
            try? await Task.sleep(for: .milliseconds(320))
            settled = true
        }
    }

    private var logo: some View {
        ZStack {
            letter(r, delay: 0.0)
            letter(au, delay: 0.1)
            letter(s, delay: 0.2)
            letters(seven)
                .rotationEffect(.degrees(turned ? 0 : 180), anchor: UnitPoint(x: sevenCenter, y: 0.5))
                .opacity(sevenIn ? 1 : 0)
                .scaleEffect(sevenIn ? 1 : 0.6, anchor: UnitPoint(x: sevenCenter, y: 0.5))
                .offset(y: sevenIn ? 0 : -26)
        }
        .frame(width: width, height: width / 4)
    }
}

/// True when the system keeps a control strip on the trailing edge (iPhone Duo folded or unfolded)
/// or the window is wide. Custom controls then stack in the trailing column so one thumb reaches them.
func prefersTrailingControls(_ insets: EdgeInsets, size: CGSize) -> Bool {
    insets.trailing >= 40 || (size.width > size.height && size.width >= 360)
}

private struct FlushBottomKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True when the system menu stands in a trailing column: the page then ends exactly where the menu does.
    var flushBottom: Bool {
        get { self[FlushBottomKey.self] }
        set { self[FlushBottomKey.self] = newValue }
    }
}

/// The name of a page, as a pill of glass in the middle of the bar.
private struct TitlePill: View {
    let text: Text

    var body: some View {
        text.font(.headline).lineLimit(1)
            .padding(.horizontal, 16)
            .frame(minHeight: 34)
            .liquidGlass(Capsule())
    }
}

extension View {
    /// Every page names itself the same way: a pill of glass with a bold title in the middle of the bar.
    func centeredTitle(_ title: LocalizedStringKey) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { TitlePill(text: Text(title)) } }
    }

    /// The same for a title that is not translated, such as a person's name.
    func centeredTitle(verbatim title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { if !title.isEmpty { TitlePill(text: Text(verbatim: title)) } } }
    }

    /// A bar of controls above a list (a search field, pills) that does not end in a hard edge: the list slides under
    /// the system's soft edge of glass (iOS 26 and later; before that it is a plain inset).
    @ViewBuilder func softHeader<Header: View>(@ViewBuilder _ header: () -> Header) -> some View {
        if #available(iOS 26.0, *) {
            self.safeAreaBar(edge: .top, spacing: 0) { header() }
        } else {
            self.safeAreaInset(edge: .top, spacing: 0) { header() }
        }
    }

    /// The same at the bottom, for a field to write in: what scrolls under it fades out instead of showing through.
    @ViewBuilder func softFooter<Footer: View>(@ViewBuilder _ footer: () -> Footer) -> some View {
        if #available(iOS 26.0, *) {
            self.safeAreaBar(edge: .bottom, spacing: 0) { footer() }
        } else {
            self.safeAreaInset(edge: .bottom, spacing: 0) { footer().background(Color.canvas) }
        }
    }
}


/// The 7 of the logo on its own, turned by `turn`: 0 is the 7, 1 is the L it comes from (half a circle round).
struct SevenMark: View {
    var height: CGFloat = 26
    var turn: Double = 0

    var body: some View {
        // The wordmark is four times as wide as it is high; the 7 is the column between 62.5% and 79.4% of it.
        let whole = height * 4
        Image("Wordmark").renderingMode(.template).resizable().scaledToFit()
            .frame(width: whole, height: height)
            .offset(x: -(1134 / 1600 - 0.5) * whole)
            .frame(width: height * 0.675, height: height)
            .clipped()
            .rotationEffect(.degrees(180 * turn))
            .accessibilityHidden(true)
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
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if tag {
                LetterDot(index: 3, size: 24, ink: Color.brand, letterScale: 0.6, glass: false)
            } else {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary)
            }
            TextField(prompt, text: $text)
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
        .frame(minHeight: 36)
        .liquidGlass(Capsule())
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
                .background(Color.ink.opacity(0.045))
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
/// and the next takes its place; the 7 begins as the L it is made of and turns over into the 7.
struct LetterDot: View {
    /// 0...4: R, A, U, 7, S.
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
    private static let spans: [ClosedRange<CGFloat>] = [
        0.0...0.2037, 0.2037...0.424, 0.424...0.625, 0.625...0.7937, 0.7937...1.0,
    ]

    var body: some View {
        let i = min(4, max(0, index))
        ZStack {
            Letter(span: Self.spans[i], seven: i == 3, ink: ink)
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
            if on { content.liquidGlass(Circle(), tint: tint, interactive: interactive) } else { content }
        }
    }

    private struct Letter: View {
        let span: ClosedRange<CGFloat>
        let seven: Bool
        let ink: Color
        @State private var turned = false
        private let width: CGFloat = 76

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
                .rotationEffect(.degrees(seven && !turned ? 180 : 0))
                .foregroundStyle(ink)
                .onAppear {
                    guard seven else { return }
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.6).delay(0.05)) { turned = true }
                }
        }
    }
}
