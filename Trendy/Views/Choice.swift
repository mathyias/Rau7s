import SwiftUI

/// One thing to choose in a window of ours.
struct Choice {
    /// `chosen` is the one of several that holds now.
    enum Kind { case plain, chosen, destructive }
    let title: LocalizedStringKey
    var symbol: String?
    var kind = Kind.plain
    /// Done often and known by its sign: it stands with the others like it in a line of signs above the list.
    var quick = false
    let action: () -> Void

    init(_ title: LocalizedStringKey, _ symbol: String? = nil, _ kind: Kind = .plain, quick: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.kind = kind
        self.quick = quick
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

/// What can be done, in the window of the app: a question with its answers side by side, a list of things to do or to
/// choose from, or bare words such as the hours in columns.
private struct ChoiceSheet: View {
    let title: Text?
    let message: Text?
    let close: LocalizedStringKey
    let options: [Choice]
    let done: (Choice?) -> Void
    @ObservedObject private var clock = ClockColumn.shared
    /// As high as what is in it.
    @State private var height: CGFloat = 280
    private static let tallest: CGFloat = 430

    /// A question has one or two answers, side by side with the way out.
    private var asks: Bool { title != nil && (options.count == 1 || options.count == 2 && bare) }
    private var bare: Bool { options.allSatisfy { $0.symbol == nil } }
    private var quick: [Choice] {
        let found = options.filter(\.quick)
        return found.count > 1 ? found : []
    }
    private var rows: [Choice] { quick.isEmpty ? options : options.filter { !$0.quick } }

    var body: some View {
        ScrollView {
            list.onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .presentationDetents(height > Self.tallest ? [.height(clock.fitting(Self.tallest)), OptionSheet.tall] : [.height(clock.fitting(height))])
        .foregroundStyle(Color.textPrimary)
        .tint(Color.brand)
        .accessibilityAction(.escape) { done(nil) }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                VStack(alignment: .leading, spacing: 6) {
                    title.font(.heading(17)).accessibilityAddTraits(.isHeader)
                    if let message { message.font(.footnote).foregroundStyle(Color.textSecondary) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4).padding(.bottom, 4)
            }
            if options.isEmpty || asks {
                // Long words go one under another.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { answers }
                    VStack(spacing: 8) { answers }
                }
            } else if bare {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(options.indices, id: \.self) { word(options[$0]) }
                }
            } else {
                if !quick.isEmpty {
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(quick.indices, id: \.self) { sign(quick[$0]) }
                    }
                }
                // What cannot be undone stands apart from the rest.
                group(rows.filter { $0.kind != .destructive })
                group(rows.filter { $0.kind == .destructive })
            }
        }
        .padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var answers: some View {
        answer(Text(close), nil, main: options.isEmpty) { done(nil) }
        ForEach(options.indices, id: \.self) { index in
            answer(Text(options[index].title), options[index].symbol, main: true) { done(options[index]) }
        }
    }

    private func answer(_ title: Text, _ symbol: String?, main: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                title.lineLimit(1).minimumScaleFactor(0.6)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(main ? Color.white : Color.textPrimary)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(main ? Color.brand : Color.ink.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(SheetPress())
    }

    /// Rows of one kind on a common ground.
    @ViewBuilder private func group(_ items: [Choice]) -> some View {
        if !items.isEmpty {
            VStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { index in
                    row(items[index])
                        .overlay(alignment: .top) {
                            if index > 0 { Rectangle().fill(Color.hairline).frame(height: 0.5).padding(.leading, 52) }
                        }
                }
            }
            .background(Color.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func row(_ item: Choice) -> some View {
        let now = item.kind == .chosen
        return Button { done(item) } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol ?? "circle").font(.system(size: 17, weight: .medium))
                    .frame(width: 26).accessibilityHidden(true)
                Text(item.title).font(.subheadline.weight(now ? .semibold : .medium))
                    .multilineTextAlignment(.leading).lineLimit(2)
                Spacer(minLength: 8)
                if now { Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(Color.brand).accessibilityHidden(true) }
            }
            .foregroundStyle(item.kind == .destructive ? Color.brand : Color.textPrimary)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(SheetPress())
        .accessibilityAddTraits(now ? .isSelected : [])
    }

    /// A round sign with its name below, like the signs of the menu.
    private func sign(_ item: Choice) -> some View {
        Button { done(item) } label: {
            VStack(spacing: 7) {
                Image(systemName: item.symbol ?? "circle").font(.system(size: 20, weight: .medium))
                    .frame(width: 54, height: 54)
                    .background(Color.ink.opacity(0.07), in: Circle())
                    .accessibilityHidden(true)
                Text(item.title).font(.caption.weight(.medium))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            }
            .foregroundStyle(Color.textPrimary)
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(SheetPress())
    }

    private func word(_ item: Choice) -> some View {
        let now = item.kind == .chosen
        return Button { done(item) } label: {
            Text(item.title).font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(now ? Color.surface : Color.textPrimary)
                .lineLimit(2).minimumScaleFactor(0.8).padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(now ? Color.textPrimary : Color.ink.opacity(0.1), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(SheetPress())
        .accessibilityAddTraits(now ? .isSelected : [])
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
}
