import SwiftUI

/// One thing to choose, in a menu or in a window of ours.
struct Choice {
    /// `chosen` is the one of several that holds now.
    enum Kind { case plain, chosen, destructive }
    let title: LocalizedStringResource
    var symbol: String?
    var kind = Kind.plain
    /// What it means, in small letters below.
    var detail: LocalizedStringResource?
    /// Done often and known by its sign: it stands with the others like it in a line above the list.
    var quick = false
    /// Leads to more: a question and its answers.
    var question: LocalizedStringResource?
    var answers: [Choice] = []
    let action: () -> Void

    init(_ title: LocalizedStringResource, _ symbol: String? = nil, _ kind: Kind = .plain, detail: LocalizedStringResource? = nil,
         quick: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.kind = kind
        self.detail = detail
        self.quick = quick
        self.action = action
    }

    /// Opens its answers in the same menu.
    init(_ title: LocalizedStringResource, _ symbol: String, asks question: LocalizedStringResource, answers: [Choice]) {
        self.init(title, symbol, .destructive) {}
        self.question = question
        self.answers = answers
    }
}

extension ReportReason {
    /// Why something is reported, one tap from doing it.
    static func choices(_ report: @escaping (ReportReason) -> Void) -> [Choice] {
        allCases.map { reason in Choice(reason.title, reason.symbol) { report(reason) } }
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
    /// A question that needs words before it is answered, in the same window as everything else that is set.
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

/// A button whose list of things to do opens as a small menu of glass right beside it. What needs words before it is
/// answered, and what holds much, has a window instead.
struct ChoiceMenu<Label: View>: View {
    var title: LocalizedStringResource?
    /// Opens by itself on this screen of the tour.
    var pose: String?
    /// Told when it opens and when it is gone.
    var opened: (Bool) -> Void = { _ in }
    @ChoiceBuilder let options: () -> [Choice]
    @ViewBuilder let label: Label
    @State private var door = MenuDoor()

    var body: some View {
        // The button gives the look and is what VoiceOver finds, the menu is opened by what lies on it.
        Button { door.open() } label: { label }
            .overlay { MenuTouch(door: door, title: title, options: options(), opened: opened).accessibilityHidden(true) }
            #if DEBUG
            .task {
                guard let pose, pose == ScreenTour.screen, !ScreenTour.posed else { return }
                ScreenTour.posed = true
                try? await Task.sleep(for: .seconds(2))
                door.open()
            }
            #endif
    }
}

/// The way to the button of the system behind a menu.
@MainActor private final class MenuDoor {
    weak var button: MenuButton?

    func open() {
        guard let button, button.isEnabled, !button.up else { return }
        if #available(iOS 17.4, *) { button.performPrimaryAction() }
    }
}

private final class MenuButton: UIButton {
    var up = false
    var opened: (Bool) -> Void = { _ in }

    /// In a wide row the menu stands by the value at its end, or it would cover what is being set.
    override func menuAttachmentPoint(for configuration: UIContextMenuConfiguration) -> CGPoint {
        guard bounds.width > 200 else { return super.menuAttachmentPoint(for: configuration) }
        return CGPoint(x: effectiveUserInterfaceLayoutDirection == .rightToLeft ? 0 : bounds.maxX, y: bounds.maxY)
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        up = true
        opened(true)
    }

    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
                                         animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        up = false
        opened(false)
    }
}

private struct MenuTouch: UIViewRepresentable {
    let door: MenuDoor
    let title: LocalizedStringResource?
    let options: [Choice]
    let opened: (Bool) -> Void

    func makeUIView(context: Context) -> MenuButton {
        let button = MenuButton(type: .custom)
        button.showsMenuAsPrimaryAction = true
        // The first stays on top, wherever the menu finds room.
        button.preferredMenuElementOrder = .fixed
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentHuggingPriority(.defaultLow, for: .vertical)
        return button
    }

    func updateUIView(_ button: MenuButton, context: Context) {
        door.button = button
        button.opened = opened
        button.isEnabled = context.environment.isEnabled
        button.overrideUserInterfaceStyle = context.environment.colorScheme == .dark ? .dark : .light
        // An open menu is left alone.
        if !button.up { button.menu = Self.menu(title, options) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MenuButton, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    private static func menu(_ title: LocalizedStringResource?, _ options: [Choice]) -> UIMenu {
        let quick = options.filter(\.quick), signs = quick.count > 1
        let rest = signs ? options.filter { !$0.quick } : options
        // What cannot be undone stands apart from the rest.
        var parts = [rest.filter { $0.kind != .destructive }, rest.filter { $0.kind == .destructive }]
            .filter { !$0.isEmpty }.map { UIMenu(options: .displayInline, children: $0.map(element)) }
        if signs { parts.insert(UIMenu(options: .displayInline, preferredElementSize: .medium, children: quick.map(element)), at: 0) }
        return UIMenu(title: title.map { String(localized: $0) } ?? "", children: parts)
    }

    private static func element(_ item: Choice) -> UIMenuElement {
        let image = item.symbol.flatMap { UIImage(systemName: $0) }
        let destructive = item.kind == .destructive
        if let question = item.question {
            return UIMenu(title: String(localized: item.title), image: image, options: destructive ? .destructive : [], children: [
                UIMenu(title: String(localized: question), options: .displayInline, children: item.answers.map(element))
            ])
        }
        return UIAction(title: String(localized: item.title), subtitle: item.detail.map { String(localized: $0) }, image: image,
                        attributes: destructive ? .destructive : [], state: item.kind == .chosen ? .on : .off) { _ in
            // The menu goes first: what comes next may be a window.
            Task { @MainActor in item.action() }
        }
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

/// A question in the window of the app: with its answers side by side, or in a list when they are several.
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
            } else {
                // What cannot be undone stands apart from the rest.
                group(options.filter { $0.kind != .destructive })
                group(options.filter { $0.kind == .destructive })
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
}

private struct SheetPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// The share sheet of the system, opened from a menu.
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
