import SwiftUI

/// One thing to choose in a panel of ours.
struct Choice {
    enum Kind { case plain, destructive }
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

/// A solid panel at the bottom, under the thumb: the words of the app at the top, then what can be done.
private struct ChoicePanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: Text?
    let message: Text?
    let close: LocalizedStringKey
    let options: [Choice]
    let done: (Choice?) -> Void
    @State private var open = false
    @State private var leaving = false

    private static let red = Color(red: 0.86, green: 0.18, blue: 0.22)
    private static let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    /// A question has one or two answers, shown as buttons; anything longer is a list.
    private var asks: Bool { title != nil && options.count <= 2 && options.allSatisfy { $0.symbol == nil } }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: proxy.size.width > 600 ? .bottomTrailing : .bottom) {
                Color.black.opacity(open ? 0.6 : 0).ignoresSafeArea()
                    .onTapGesture { leave(nil) }
                    .accessibilityHidden(true)
                ViewThatFits(in: .vertical) {
                    panel
                    ScrollView { panel }.scrollIndicators(.hidden)
                }
                .background(Color.surface, in: Self.shape)
                .clipShape(Self.shape)
                .overlay { Self.shape.strokeBorder(Color.hairline, lineWidth: 1) }
                .frame(maxWidth: 400)
                .padding(12)
                .opacity(open ? 1 : 0)
                .offset(y: open || reduceMotion ? 0 : 60)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { leave(nil) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: proxy.size.width > 600 ? .bottomTrailing : .bottom)
        }
        .foregroundStyle(Color.textPrimary)
        .tint(Color.brand)
        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.26)) { open = true } }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                VStack(alignment: .leading, spacing: 8) {
                    title.font(.display(19)).accessibilityAddTraits(.isHeader)
                    if let message { message.font(.subheadline).foregroundStyle(Color.textSecondary) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6).padding(.top, 8).padding(.bottom, asks ? 18 : 8)
            }
            if asks {
                VStack(spacing: 8) {
                    ForEach(options.indices, id: \.self) { index in
                        let item = options[index]
                        block(item.title, fill: item.kind == .destructive ? Self.red : Color.brand, ink: .white) { leave(item) }
                    }
                }
                .padding(.bottom, options.isEmpty ? 0 : 8)
            } else {
                ForEach(options.indices, id: \.self) { index in
                    if index > 0 { Rectangle().fill(Color.hairline).frame(height: 1).padding(.horizontal, 6) }
                    row(options[index])
                }
                Color.clear.frame(height: 8)
            }
            block(close, fill: options.isEmpty ? Color.brand : Color.ink.opacity(0.1), ink: options.isEmpty ? .white : .textPrimary) { leave(nil) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func block(_ title: LocalizedStringKey, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.display(15)).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(ink)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity).frame(height: 48)
                .background(fill, in: Tile())
                .contentShape(Tile())
        }
        .buttonStyle(PanelPress())
    }

    private func row(_ item: Choice) -> some View {
        Button { leave(item) } label: {
            HStack(spacing: 14) {
                if let symbol = item.symbol {
                    Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(width: 26)
                }
                Text(item.title).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(item.kind == .destructive ? Color.brand : Color.textPrimary)
            .padding(.horizontal, 6).frame(minHeight: 50)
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
