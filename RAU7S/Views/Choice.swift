import SwiftUI

/// One thing to choose in a panel of ours.
struct Choice {
    /// `chosen` is the one of several that holds now, on the colour of the sign like the open place in the menu.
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
    /// A question or a list of things to do, in place of the menus and questions of the system, which look like another app.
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
    /// The cover itself: it comes and goes without the movement of the system, the panel moves on its own.
    @State private var up = false
    /// Done once the panel is gone, since it may open something else.
    @State private var next: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented, initial: true) { _, now in
                if now != up { plainly { up = now } }
            }
            .fullScreenCover(isPresented: $up, onDismiss: {
                if isPresented { isPresented = false }
                let action = next
                next = nil
                action?()
            }) {
                ChoicePanel(title: title, message: message, close: close, options: options()) { choice in
                    next = choice?.action ?? closed
                    plainly { up = false }
                }
                .environment(\.colorScheme, scheme)
                .presentationBackground(.clear)
            }
    }

    private func plainly(_ change: () -> Void) {
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet, change)
    }
}

/// The menu at the side opened towards the words: glass of the same roundness, on the same spot over the edge, every sign
/// in the column where the signs of the menu stand, and the way out the lowest of them.
private struct ChoicePanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: Text?
    let message: Text?
    let close: LocalizedStringKey
    let options: [Choice]
    let done: (Choice?) -> Void
    @State private var open = false
    @State private var leaving = false

    private static let shape = RoundedRectangle(cornerRadius: Rail.width / 2, style: .continuous)
    /// A question has one or two answers; anything longer is a list.
    private var asks: Bool { title != nil && options.count <= 2 }

    var body: some View {
        GeometryReader { proxy in
            let column = proxy.safeAreaInsets.trailing >= 40 ? proxy.safeAreaInsets.trailing : 0
            let edge = column > 0 ? Rail.middle(column) - Rail.width / 2 : 14
            let low = column > 0 ? Rail.low : proxy.safeAreaInsets.bottom + 10
            let room = proxy.size.width + proxy.safeAreaInsets.leading + column - 2 * edge
            ZStack(alignment: .bottomTrailing) {
                Color.black.opacity(open ? 0.5 : 0)
                    .onTapGesture { leave(nil) }
                    .accessibilityHidden(true)
                ViewThatFits(in: .vertical) {
                    panel
                    ScrollView { panel }.scrollIndicators(.hidden)
                }
                .frame(width: min(room, title == nil ? 280 : 330))
                // Dark enough to be read over any picture, still glass at the edges.
                .background(Color.canvas.opacity(0.78), in: Self.shape)
                .clipShape(Self.shape)
                .liquidGlass(Self.shape)
                .scaleEffect(open || reduceMotion ? 1 : 0.3, anchor: .bottomTrailing)
                .opacity(open ? 1 : 0)
                .padding(.trailing, edge).padding(.bottom, low)
                .padding(.top, proxy.safeAreaInsets.top + 12)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { leave(nil) }
            }
            .ignoresSafeArea()
        }
        .foregroundStyle(Color.textPrimary)
        .tint(Color.brand)
        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.3, extraBounce: 0.08)) { open = true } }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let title {
                VStack(alignment: .leading, spacing: 8) {
                    title.font(.display(18)).accessibilityAddTraits(.isHeader)
                    if let message { message.font(.subheadline).foregroundStyle(Color.textSecondary) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 15).padding(.top, 15).padding(.bottom, 12)
            }
            ForEach(options.indices, id: \.self) { index in
                let item = options[index]
                row(item.title, item.symbol ?? (asks ? "checkmark" : "chevron.right"),
                    fill: item.kind == .plain && !asks ? .clear : Color.brand, faint: item.symbol == nil && !asks) { leave(item) }
            }
            // Nothing to choose: what closes it is the one answer.
            row(close, options.isEmpty ? "checkmark" : "xmark", fill: options.isEmpty ? Color.brand : Color.ink.opacity(0.14),
                quiet: !options.isEmpty) { leave(nil) }
        }
        .padding(5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ title: LocalizedStringKey, _ symbol: String, fill: Color, faint: Bool = false, quiet: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                    .foregroundStyle(quiet ? Color.textSecondary : Color.textPrimary)
                Spacer(minLength: 0)
                Image(systemName: symbol).font(.system(size: faint ? 14 : 18, weight: .bold))
                    .foregroundStyle(fill == Color.brand ? Color.white : faint ? Color.textSecondary : Color.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(fill, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(.leading, 15).frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PanelPress())
    }

    private func leave(_ choice: Choice?) {
        guard !leaving else { return }
        leaving = true
        withAnimation(.easeIn(duration: 0.15)) { open = false } completion: { done(choice) }
    }
}

private struct PanelPress: ButtonStyle {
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
