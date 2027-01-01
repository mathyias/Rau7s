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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: open) { label }
            .background { MenuSpot(door: door).accessibilityHidden(true) }
            .onDisappear { door.close(gliding: false) }
            #if DEBUG
            .task {
                guard let pose, pose == ScreenTour.screen, !ScreenTour.posed else { return }
                ScreenTour.posed = true
                try? await Task.sleep(for: .seconds(2))
                open()
            }
            #endif
    }

    private func open() { door.open(title, options(), dark: scheme == .dark, still: reduceMotion, told: opened) }
}

extension View {
    /// What every small menu lies on, the list of the feeds too.
    func menuGlass() -> some View {
        // The picture under the glass must not come up through the words.
        background(Color.canvas.opacity(0.7), in: RoundedRectangle(cornerRadius: 22, style: .continuous)).glassPanel()
    }
}

/// Where the button is.
private struct MenuSpot: UIViewRepresentable {
    let door: MenuDoor

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { door.spot = view }
}

/// Lays an open menu on the window itself, over whatever is shown there, and takes it away again. The keyboard stays.
@MainActor private final class MenuDoor {
    weak var spot: UIView?
    private var host: UIHostingController<MenuCover>?
    private var told: (Bool) -> Void = { _ in }
    private var still = false

    func open(_ title: LocalizedStringResource?, _ options: [Choice], dark: Bool, still: Bool, told: @escaping (Bool) -> Void) {
        guard host == nil, !options.isEmpty, let spot, let window = spot.window else { return }
        var place = spot.convert(spot.bounds, to: window)
        // In a wide row the menu hangs from the value at its end.
        if place.width > 200 { place = CGRect(x: place.maxX - 44, y: place.minY, width: 44, height: place.height) }
        var room = window.bounds.inset(by: window.safeAreaInsets).insetBy(dx: 8, dy: 8)
        let keys = window.keyboardLayoutGuide.layoutFrame.minY
        if keys > 120, keys - 8 < room.maxY { room.size.height = keys - 8 - room.minY }
        let host = UIHostingController(rootView: MenuCover(title: title, options: options, place: place, room: room, still: still, scheme: dark ? .dark : .light) { [weak self] choice in
            self?.close { choice?.action() }
        })
        host.overrideUserInterfaceStyle = dark ? .dark : .light
        host.view.backgroundColor = .clear
        host.view.frame = window.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.accessibilityViewIsModal = true
        window.addSubview(host.view)
        self.host = host
        self.told = told
        self.still = still
        told(true)
        UIAccessibility.post(notification: .screenChanged, argument: host.view)
    }

    /// `then` is done once the menu is gone: what comes next may be a window.
    func close(gliding: Bool = true, then: @escaping () -> Void = {}) {
        guard let host else { return }
        self.host = nil
        host.view.isUserInteractionEnabled = false
        UIView.animate(withDuration: gliding && !still ? 0.15 : 0, delay: 0, options: [.curveEaseIn]) { host.view.alpha = 0 } completion: { _ in
            host.view.removeFromSuperview()
            self.told(false)
            UIAccessibility.post(notification: .screenChanged, argument: self.spot)
            then()
        }
    }
}

/// The open menu, and the rest of the screen, where a tap closes it.
private struct MenuCover: View {
    let title: LocalizedStringResource?
    let options: [Choice]
    /// The button it belongs to.
    let place: CGRect
    /// What it may cover.
    let room: CGRect
    let still: Bool
    let scheme: ColorScheme
    let done: (Choice?) -> Void
    @State private var up = false
    /// The question whose answers are shown in place of the list.
    @State private var asked: Choice?
    @State private var height: CGFloat = 0
    @State private var screen: CGSize?
    private static let width: CGFloat = 244, row: CGFloat = 46

    private var list: [Choice] { asked?.answers ?? options }
    private var heading: LocalizedStringResource? { asked?.question ?? title }

    /// Under the button, or over it where there is no room under it, or beside one that stands in the column of the clock.
    private var frame: CGRect {
        let high = min(height, room.height), wide = min(Self.width, room.width)
        var at = CGPoint(x: place.midX > room.midX ? place.maxX - wide : place.minX, y: place.maxY + 6)
        if place.minX >= room.maxX - 8 {
            at.y = place.midY - high / 2
        } else if at.y + high > room.maxY, place.minY - 6 - high >= room.minY {
            at.y = place.minY - 6 - high
        }
        at.x = min(max(at.x, room.minX), room.maxX - wide)
        at.y = min(max(at.y, room.minY), room.maxY - high)
        return CGRect(x: at.x, y: at.y, width: wide, height: high)
    }

    var body: some View {
        let frame = self.frame
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .onTapGesture { done(nil) }
                .accessibilityHidden(true)
            ScrollViewReader { reader in
                ScrollView {
                    content.onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height = $0 }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: height > 0) {
                    if let now = list.firstIndex(where: { $0.kind == .chosen }) { reader.scrollTo(now, anchor: .center) }
                }
            }
            .frame(width: frame.width, height: max(1, frame.height))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .menuGlass()
            // It grows out of its button.
            .scaleEffect(up || still ? 1 : 0.7, anchor: UnitPoint(x: (place.midX - frame.minX) / max(1, frame.width),
                                                                  y: (place.midY - frame.minY) / max(1, frame.height)))
            .opacity(up ? 1 : 0)
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { done(nil) }
        }
        .ignoresSafeArea()
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .environment(\.colorScheme, scheme)
        .onChange(of: height > 0, initial: true) { _, known in
            if known { withAnimation(still ? .easeOut(duration: 0.15) : .snappy(duration: 0.24)) { up = true } }
        }
        // The phone is folded or turned: the button is somewhere else now.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { new in
            if let screen, screen != new { done(nil) }
            screen = new
        }
    }

    private var content: some View {
        let quick = list.filter(\.quick), signs = quick.count > 1
        let signed = list.contains { $0.symbol != nil }
        // What cannot be undone stands apart from the rest.
        let last = list.indices.last { list[$0].kind != .destructive && !(signs && list[$0].quick) }
        return VStack(alignment: .leading, spacing: 0) {
            if let heading {
                Button { change(to: nil) } label: {
                    HStack(spacing: 8) {
                        if asked != nil { Image(systemName: "chevron.left").font(.footnote.weight(.semibold)).accessibilityHidden(true) }
                        Text(heading).font(.footnote).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 6).contentShape(Rectangle())
                }
                .disabled(asked == nil)
            }
            if signs {
                HStack(alignment: .top, spacing: 0) { ForEach(quick.indices, id: \.self) { sign(quick[$0]) } }
                    .padding(.horizontal, 6).padding(.vertical, 4)
                if quick.count < list.count { line(0) }
            }
            ForEach(list.indices, id: \.self) { index in
                if !(signs && list[index].quick) {
                    row(list[index], signed: signed).id(index)
                    if index < list.count - 1 { line(index == last ? 0 : signed ? 50 : 16) }
                }
            }
        }
        .buttonStyle(MenuPress())
        .foregroundStyle(Color.textPrimary)
    }

    private func line(_ inset: CGFloat) -> some View {
        Rectangle().fill(Color.hairline).frame(height: 0.5).padding(.leading, inset).accessibilityHidden(true)
    }

    private func change(to question: Choice?) { withAnimation(still ? nil : .snappy(duration: 0.24)) { asked = question } }

    private func choose(_ item: Choice) { if item.question != nil { change(to: item) } else { done(item) } }

    private func sign(_ item: Choice) -> some View {
        Button { choose(item) } label: {
            VStack(spacing: 6) {
                Image(systemName: item.symbol ?? "circle").font(.system(size: 18, weight: .medium)).frame(height: 24).accessibilityHidden(true)
                Text(item.title).font(.caption2.weight(.medium)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
            }
            .padding(.vertical, 8).padding(.horizontal, 2)
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
    }

    private func row(_ item: Choice, signed: Bool) -> some View {
        let now = item.kind == .chosen
        return Button { choose(item) } label: {
            HStack(spacing: 10) {
                if signed {
                    ZStack { if let symbol = item.symbol { Image(systemName: symbol).font(.system(size: 15, weight: .medium)) } }
                        .frame(width: 24).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.subheadline.weight(now ? .semibold : .medium)).lineLimit(2)
                    if let detail = item.detail { Text(detail).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(2) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                if now { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Color.brand).accessibilityHidden(true) }
                if item.question != nil { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.textSecondary).accessibilityHidden(true) }
            }
            .foregroundStyle(item.kind == .destructive ? Color.brand : Color.textPrimary)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: Self.row, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(now ? .isSelected : [])
    }
}

/// The row under the finger is a little lighter.
private struct MenuPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(Color.ink.opacity(configuration.isPressed ? 0.1 : 0))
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
        .sheetHeights(height > Self.tallest ? [.height(clock.fitting(Self.tallest)), OptionSheet.tall] : [.height(clock.fitting(height))])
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
