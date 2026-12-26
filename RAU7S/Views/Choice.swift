import SwiftUI

/// One thing to choose in a window of ours.
struct Choice {
    /// `chosen` is the one of several that holds now.
    enum Kind { case plain, chosen, destructive }
    let title: LocalizedStringKey
    var symbol: String?
    var kind = Kind.plain
    let action: () -> Void

    init(_ title: LocalizedStringKey, _ symbol: String? = nil, _ kind: Kind = .plain, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.kind = kind
        self.action = action
    }
}

@resultBuilder enum ChoiceBuilder {
    static func buildExpression(_ choice: Choice) -> [Choice] { [choice] }
    static func buildBlock(_ parts: [Choice]...) -> [Choice] { parts.flatMap { $0 } }
    static func buildOptional(_ part: [Choice]?) -> [Choice] { part ?? [] }
    static func buildEither(first: [Choice]) -> [Choice] { first }
    static func buildEither(second: [Choice]) -> [Choice] { second }
    static func buildArray(_ parts: [[Choice]]) -> [Choice] { parts.flatMap { $0 } }
}

extension View {
    /// A question or a list of things to do, in the same window as everything else that is set.
    func choice(_ title: LocalizedStringKey, message: LocalizedStringKey? = nil, isPresented: Binding<Bool>,
                close: LocalizedStringKey = "Anuluj", closed: @escaping () -> Void = {},
                @ChoiceBuilder options: @escaping () -> [Choice]) -> some View {
        modifier(ChoiceCover(isPresented: isPresented, title: Text(title), message: message.map { Text($0) },
                             close: close, closed: closed, options: options))
    }

    /// Something to be read, and closed.
    func notice(_ title: LocalizedStringKey, _ text: Binding<String?>) -> some View {
        modifier(ChoiceCover(isPresented: Binding(get: { text.wrappedValue != nil }, set: { if !$0 { text.wrappedValue = nil } }),
                             title: Text(title), message: Text(verbatim: text.wrappedValue ?? ""), close: "OK", closed: {}, options: { [] }))
    }
}

/// A button that opens a list of things to do.
struct ChoiceMenu<Label: View>: View {
    /// Opens by itself on this screen of the tour.
    var pose: String?
    @ChoiceBuilder let options: () -> [Choice]
    @ViewBuilder let label: Label
    @State private var open = false

    var body: some View {
        Button { open = true } label: { label }
            .modifier(ChoiceCover(isPresented: $open, title: nil, message: nil, close: "Anuluj", closed: {}, options: options))
            #if DEBUG
            .task {
                guard let pose, pose == ScreenTour.screen, !ScreenTour.posed else { return }
                ScreenTour.posed = true
                try? await Task.sleep(for: .seconds(2))
                open = true
            }
            #endif
    }
}

private struct ChoiceCover: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Binding var isPresented: Bool
    let title: Text?
    let message: Text?
    let close: LocalizedStringKey
    let closed: () -> Void
    let options: () -> [Choice]
    /// The window itself. What it asks about is kept until it is gone, or its words would vanish while it goes.
    @State private var up = false
    /// Done once the panel is gone, since it may open something else.
    @State private var next: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented, initial: true) { _, now in
                if now != up { up = now }
            }
            .sheet(isPresented: $up, onDismiss: {
                if isPresented { isPresented = false }
                // Pulled down it was closed without an answer.
                let action = next ?? closed
                next = nil
                action()
            }) {
                ChoiceSheet(title: title, message: message, close: close, options: options()) { choice in
                    next = choice?.action
                    up = false
                }
                .optionSheet(scheme)
            }
    }
}

/// What can be done, one under another, in the window of the app.
private struct ChoiceSheet: View {
    let title: Text?
    let message: Text?
    let close: LocalizedStringKey
    let options: [Choice]
    let done: (Choice?) -> Void
    /// As high as what is in it.
    @State private var height: CGFloat = 280
    private static let tallest: CGFloat = 470

    /// A question has one or two answers; anything longer is a list.
    private var asks: Bool { title != nil && options.count <= 2 }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                list.onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .onAppear {
                // In a long list, such as the hours, the one that holds now is in sight.
                if options.count > 7, let now = options.firstIndex(where: { $0.kind == .chosen }) { reader.scrollTo(now, anchor: .center) }
            }
        }
        .presentationDetents(height > Self.tallest ? [.height(Self.tallest), OptionSheet.tall] : [.height(height)])
        .foregroundStyle(Color.textPrimary)
        .tint(Color.brand)
        .accessibilityAction(.escape) { done(nil) }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                VStack(alignment: .leading, spacing: 6) {
                    title.font(.display(17)).accessibilityAddTraits(.isHeader)
                    if let message { message.font(.footnote).foregroundStyle(Color.textSecondary) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4).padding(.bottom, 8)
            }
            ForEach(options.indices, id: \.self) { index in
                let item = options[index]
                row(item, main: asks).id(index)
            }
            Button { done(nil) } label: {
                Text(close).font(.subheadline.weight(.semibold))
                    .foregroundStyle(options.isEmpty ? Color.white : Color.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    // Nothing to choose: what closes it is the one answer.
                    .background(options.isEmpty ? Color.brand : .clear, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(SheetPress())
        }
        .padding(.horizontal, 16).padding(.top, 26).padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ item: Choice, main: Bool) -> some View {
        // The one that holds now is filled like the chosen style in the window of the music.
        let fill = item.kind == .chosen ? Color.textPrimary : main ? Color.brand : Color.ink.opacity(0.1)
        let words = item.kind == .chosen ? Color.surface : main ? Color.white : item.kind == .destructive ? Color.brand : Color.textPrimary
        return Button { done(item) } label: {
            HStack(spacing: 12) {
                if let symbol = item.symbol {
                    Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 22).accessibilityHidden(true)
                }
                Text(item.title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                if item.symbol != nil || !asks { Spacer(minLength: 0) }
                if item.kind == .chosen { Image(systemName: "checkmark").font(.footnote.weight(.bold)).accessibilityHidden(true) }
            }
            .foregroundStyle(words)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(SheetPress())
        .accessibilityAddTraits(item.kind == .chosen ? .isSelected : [])
    }
}

private struct SheetPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// The share sheet of the system, opened from a list of ours once that is gone.
@MainActor
enum ShareSheet {
    static func show(_ item: Any, done: @escaping () -> Void = {}) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
              var top = scene.keyWindow?.rootViewController else { return done() }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        sheet.completionWithItemsHandler = { activity, completed, _, _ in if completed || activity == nil { done() } }
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        top.present(sheet, animated: true)
    }

    static func film(_ url: URL) async throws {
        let data = try await MediaLoader.data(url)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Trendy-\(UUID().uuidString).mp4")
        try data.write(to: file)
        show(file) { try? FileManager.default.removeItem(at: file) }
    }
}
