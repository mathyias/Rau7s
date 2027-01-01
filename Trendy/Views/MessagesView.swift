import SwiftUI

private func shortTime(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) { return date.formatted(.dateTime.hour().minute()) }
    return date.formatted(.dateTime.day().month(.abbreviated))
}

/// What the right segment shows on the unfolded Duo.
private enum Pane: Equatable {
    case none
    case new
    case chat(Person)
}

/// Private conversations. Messages from people who are not friends wait in "Prośby".
/// Folded: one list, a chat opens as a page. Unfolded: two segments, the conversations on the left and the open
/// conversation (or the choice of a person to write to) on the right, as on Instagram.
struct MessagesView: View {
    /// Folded: opens a conversation as a page.
    let open: (Person) -> Void
    @EnvironmentObject private var store: SocialStore
    /// The row whose tiles are out.
    @State private var swiped: String?
    private enum Filter { case chats, requests, hidden }
    @State private var filter = Filter.chats
    @State private var search = ""
    @State private var pane = Pane.none
    @State private var wide = false
    /// The conversation the person is about to delete (they are asked once).
    @State private var deleting: MessageThread?
    @State private var problem: String?

    private var openChat: Person? {
        if case .chat(let person) = pane { return person }
        return nil
    }
    private var showRequests: Bool { filter == .requests }
    private var messaging: Messaging { store.messaging }
    private var requests: [MessageThread] { messaging.requests.filter { !store.isBlocked($0.other) } }
    private var hidden: [MessageThread] { messaging.hiddenConversations.filter { !store.isBlocked($0.other) } }
    private var rows: [MessageThread] {
        let base: [MessageThread]
        switch filter {
        case .chats: base = messaging.conversations
        case .requests: base = requests
        case .hidden: base = hidden
        }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return base.filter { !store.isBlocked($0.other) }.filter {
            query.isEmpty || store.name($0.other).lowercased().contains(query)
                || store.nick($0.other).lowercased().contains(query) || $0.last.lowercased().contains(query)
        }
    }

    private func hide(_ thread: MessageThread) {
        if pane == .chat(thread.other) { pane = .none }
        Task { do { try await messaging.hide(thread.id) } catch { problem = CloudFailure.describe(error) } }
    }

    private func unhide(_ thread: MessageThread) {
        Task { do { try await messaging.unhide(thread.id) } catch { problem = CloudFailure.describe(error) } }
    }

    private func remove(_ thread: MessageThread) {
        if pane == .chat(thread.other) { pane = .none }
        Task { do { try await messaging.delete(thread.id) } catch { problem = CloudFailure.describe(error) } }
    }

    @ViewBuilder private func menu(_ thread: MessageThread) -> some View {
        if filter == .hidden {
            Button { unhide(thread) } label: { Label("Przywróć", systemImage: "tray.and.arrow.up") }
        } else {
            Button { hide(thread) } label: { Label("Ukryj", systemImage: "eye.slash") }
        }
        Button(role: .destructive) { deleting = thread } label: { Label("Usuń", systemImage: "trash") }
    }

    /// The conversations. A swipe to the left opens two tiles at the end of a row; the row only gets narrower by them, so
    /// it is always clear whose conversation it is.
    private func list(chosen: Person?, open: @escaping (Person) -> Void) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { thread in
                    SwipeRow(id: thread.id, opened: $swiped) { open(thread.other) } content: {
                        ThreadRow(thread: thread)
                    } tiles: {
                        if filter == .hidden {
                            SwipeTile("Przywróć", "tray.and.arrow.up.fill") { swiped = nil; unhide(thread) }
                        } else {
                            SwipeTile("Ukryj", "eye.slash.fill") { swiped = nil; hide(thread) }
                        }
                        SwipeTile("Usuń", "trash.fill", destructive: true) { swiped = nil; deleting = thread }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 4)
                    .background(chosen == thread.other ? Color.ink.opacity(0.10) : .clear)
                    .overlay(alignment: .bottom) {
                        if thread.id != rows.last?.id {
                            // From the name to the end of the row.
                            Rectangle().fill(Color.hairline).frame(height: 1).padding(.leading, 84).padding(.trailing, 16)
                        }
                    }
                    .modifier(OldMenu { menu(thread) })
                }
            }
        }
        .onChange(of: filter) { swiped = nil }
        #if DEBUG
        .task {
            guard ScreenTour.screen == "messageswipe" else { return }
            try? await Task.sleep(for: .seconds(2))
            swiped = rows.first?.id
        }
        #endif
    }

    var body: some View {
        GeometryReader { proxy in
            Group {
                if proxy.size.width >= 630 {
                    TwoSegments(leftWidth: min(380, proxy.size.width * 0.38)) {
                    VStack(spacing: 0) {
                        if rows.isEmpty {
                            empty(compact: true)
                        } else {
                            list(chosen: openChat) { pane = .chat($0) }
                        }
                    }
                    .hidingHeader(String(localized: "Wiadomości")) {
                        VStack(spacing: 0) {
                            Text("Wiadomości").font(.heading(17))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 20).padding(.top, 14)
                                .accessibilityAddTraits(.isHeader)
                                .leaves(0)
                            searchField
                            tabs
                        }
                    }
                } right: {
                    detail
                }
            } else {
                narrow
            }
            }
            .onChange(of: proxy.size.width >= 630, initial: true) { _, new in wide = new }
        }
        .background(Color.canvas.ignoresSafeArea())
        // Unfolded, the list on the left already says "Wiadomości"; the new message is the glass button of the bar.
        .centeredTitle(verbatim: wide ? "" : String(localized: "Wiadomości"))
        .rail {
            if wide {
                Button { pane = .new } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("Nowa wiadomość")
            } else {
                NavigationLink(value: Route.newMessage) { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("Nowa wiadomość")
            }
        }
        .choice("Usunąć rozmowę?",
                message: "Rozmowa zniknie tylko u Ciebie, a druga osoba zachowa swoją kopię. Nowa wiadomość od niej otworzy ją od początku.",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let thread = deleting { Choice("Usuń rozmowę", nil, .destructive) { remove(thread) } }
        }
        .notice("Nie udało się", $problem)
    }

    private var searchField: some View {
        SearchField(text: $search, prompt: "Szukaj rozmów")
            .padding(.horizontal, 16).padding(.top, 8)
            .leaves(1)
    }

    @ViewBuilder private var detail: some View {
        switch pane {
        case .none:
            VStack(spacing: 12) {
                Image(systemName: "paperplane").font(.system(size: 44, weight: .ultraLight))
                    .foregroundStyle(Color.textSecondary)
                Text("Twoje wiadomości").font(.title3.weight(.semibold))
                Text("Wybierz rozmowę albo zacznij nową.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .new:
            NewMessageView(embedded: true) { person in pane = .chat(person) }
        case .chat(let person):
            ChatView(person: person, embedded: true, onLeave: { pane = .none }).id(person)
        }
    }

    private var narrow: some View {
        VStack(spacing: 0) {
            if rows.isEmpty {
                empty(compact: false)
            } else {
                list(chosen: nil, open: open)
            }
        }
        .hidingHeader(String(localized: "Wiadomości")) {
            VStack(spacing: 0) {
                searchField
                tabs
            }
        }
    }

    private var tabs: some View {
        var items: [GlassTabs<Filter>.Item] = [.init(value: .chats, title: "Rozmowy"),
                                               .init(value: .requests, title: "Prośby", badge: requests.count)]
        if !hidden.isEmpty || filter == .hidden { items.append(.init(value: .hidden, title: "Ukryte")) }
        return GlassTabs(items: items, selected: filter, stretched: true) { filter = $0 }
            .padding(.horizontal, 16)
            .padding(.top, 8).padding(.bottom, 8)
            .leaves(2)
    }

    @ViewBuilder private func empty(compact: Bool) -> some View {
        if filter == .hidden {
            ContentUnavailableView {
                Label("Brak ukrytych rozmów", systemImage: "eye.slash")
            } description: {
                Text("Ukryta rozmowa wróci na listę, gdy ktoś w niej napisze.")
            }
        } else if !search.isEmpty {
            ContentUnavailableView.search(text: search)
        } else if showRequests {
            ContentUnavailableView {
                Label("Brak próśb", systemImage: "tray")
            } description: {
                Text("Wiadomości od osób spoza znajomych pojawią się tutaj. Zobaczysz je dopiero po akceptacji.")
            }
        } else {
            ContentUnavailableView {
                Label("Brak rozmów", systemImage: "bubble.left")
            } description: {
                Text("Napisz do znajomego albo do kogoś z Odkrywaj.")
            }
        }
    }
}

/// A row that makes room for two tiles at its end when it is swiped to the left. Those of the system go over the column of the
/// clock as well and push the row off the screen, so these are our own.
private struct SwipeRow<Content: View, Tiles: View>: View {
    let id: String
    @Binding var opened: String?
    let open: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let tiles: Tiles
    @State private var drag: CGFloat = 0
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Two tiles, the gap between them and the one before them.
    private static var room: CGFloat { 2 * SwipeTile.side + 2 * 8 }

    private var shown: CGFloat { min(Self.room, max(0, (opened == id ? Self.room : 0) - drag)) }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                guard !dragging else { return }
                if opened != nil { move { opened = nil } } else { open() }
            } label: { content.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            HStack(spacing: 8) { tiles }
                .padding(.leading, 8)
                .frame(width: Self.room)
                .opacity(shown / Self.room)
                .frame(width: shown, alignment: .leading)
                .clipped()
                .allowsHitTesting(opened == id && !dragging)
                .accessibilityHidden(true)
        }
        .sidePan { distance in
            dragging = true
            drag = distance
        } ended: { speed in
            let stays = speed < -300 || (speed < 300 && shown > Self.room / 2)
            move {
                drag = 0
                if stays { opened = id } else if opened == id { opened = nil }
            }
            // The finger that has just let go is not a tap.
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                dragging = false
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityActions { tiles }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: opened)
    }

    private func move(_ change: () -> Void) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.25), change) }
}

/// Before iOS 18 a row cannot follow the finger sideways, so its two tiles are in a menu.
private struct OldMenu<Items: View>: ViewModifier {
    @ViewBuilder let items: () -> Items

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *) { content } else { content.contextMenu(menuItems: items) }
    }
}

private struct SwipeTile: View {
    static let side: CGFloat = 46
    let title: LocalizedStringKey
    let symbol: String
    let destructive: Bool
    let run: () -> Void

    init(_ title: LocalizedStringKey, _ symbol: String, destructive: Bool = false, run: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.destructive = destructive
        self.run = run
    }

    var body: some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(destructive ? Color.white : Color.textPrimary)
                .frame(width: Self.side, height: Self.side)
                .background(destructive ? Color(red: 0.86, green: 0.18, blue: 0.22) : Color.ink.opacity(0.14), in: Tile())
                .contentShape(Tile())
        }
        .buttonStyle(RailPress())
        .accessibilityLabel(title)
    }
}

private extension View {
    /// Follows a finger that goes sideways and leaves one that goes up or down to the list.
    @ViewBuilder func sidePan(moved: @escaping (CGFloat) -> Void, ended: @escaping (CGFloat) -> Void) -> some View {
        if #available(iOS 18.0, *) { gesture(SidePan(moved: moved, ended: ended)) } else { self }
    }
}

@available(iOS 18.0, *)
private struct SidePan: UIGestureRecognizerRepresentable {
    let moved: (CGFloat) -> Void
    let ended: (CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) * 1.3
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: moved(pan.translation(in: pan.view).x)
        case .ended: ended(pan.velocity(in: pan.view).x)
        case .cancelled, .failed: ended(0)
        default: break
        }
    }
}

private struct ThreadRow: View {
    @EnvironmentObject private var store: SocialStore
    let thread: MessageThread

    private var unread: Bool { store.messaging.isUnread(thread) }
    private var mine: Bool { thread.lastFrom == store.viewer }

    var body: some View {
        HStack(spacing: 14) {
            Avatar(person: thread.other, size: 54)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    PersonText(person: thread.other, name: true)
                        .font(.body.weight(unread ? .bold : .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let updated = thread.updated {
                        Text(shortTime(updated)).font(.caption)
                            .foregroundStyle(unread ? Color.brand : Color.textSecondary)
                    }
                }
                Text((mine ? String(localized: "Ty: ") : "") + thread.last)
                    .font(.subheadline)
                    .foregroundStyle(unread ? Color.ink : Color.textSecondary)
                    .lineLimit(1)
                if thread.status == "request" && thread.starter == store.viewer {
                    Text("Czeka na akceptację").font(.caption).foregroundStyle(Color.textSecondary)
                } else if thread.status == "declined" {
                    Text("Odrzucona").font(.caption).foregroundStyle(Color.textSecondary)
                }
            }
            if unread {
                Circle().fill(Color.brand).frame(width: 10, height: 10)
                    .accessibilityLabel("Nieprzeczytana")
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

/// Pick a person to write to: friends first, then everyone who accepts messages.
struct NewMessageView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var search = ""
    /// Unfolded: shown in the right segment, a choice calls `pick` instead of opening a page.
    var embedded = false
    var pick: ((Person) -> Void)?

    init(embedded: Bool = false, pick: ((Person) -> Void)? = nil) {
        self.embedded = embedded
        self.pick = pick
    }

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private var candidates: [Person] {
        let all = store.people.filter { $0 != store.viewer && store.canMessage($0) }
        let found = query.isEmpty ? all : all.filter {
            store.name($0).lowercased().contains(query) || store.handle($0).lowercased().contains(query)
        }
        return found.sorted {
            let left = store.relation(to: $0) == .friend, right = store.relation(to: $1) == .friend
            return left != right ? left : store.name($0) < store.name($1)
        }
    }

    private func row(_ person: Person) -> some View {
        HStack(spacing: 12) {
            Avatar(person: person, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                PersonText(person: person, name: true).font(.subheadline.weight(.bold))
                Text(store.nick(person)).font(.footnote).foregroundStyle(Color.textSecondary)
            }
            Spacer()
            if store.relation(to: person) != .friend {
                Text("Prośba").font(.caption).foregroundStyle(Color.textSecondary)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            List(candidates, id: \.self) { person in
                if let pick {
                    Button { pick(person) } label: { row(person) }
                        .buttonStyle(.plain)
                        .modifier(PersonLine(first: person == candidates.first, last: person == candidates.last))
                } else {
                    NavigationLink(value: Route.chat(person)) { row(person) }
                        .navigationLinkIndicatorVisibility(.hidden)
                        .modifier(PersonLine(first: person == candidates.first, last: person == candidates.last))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .overlay {
                if candidates.isEmpty {
                    ContentUnavailableView(query.isEmpty ? LocalizedStringKey("Brak osób") : LocalizedStringKey("Brak wyników"),
                                           systemImage: "person.crop.circle.badge.questionmark",
                                           description: Text("Spróbuj innej nazwy lub nicku."))
                }
            }
        }
        .softHeader {
            VStack(spacing: 0) {
                if embedded {
                    Text("Nowa wiadomość").font(.headline).frame(maxWidth: .infinity).padding(.top, 14)
                }
                SearchField(text: $search, prompt: "Szukaj osoby")
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        // Whoever is not on this phone yet is looked for on the server.
        .task(id: query) {
            guard !query.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await store.search(query) }
        }
        .background { if !embedded { Color.canvas.ignoresSafeArea() } }
        .modifier(NewMessageTitle(embedded: embedded))
    }
}

private struct NewMessageTitle: ViewModifier {
    let embedded: Bool
    func body(content: Content) -> some View {
        if embedded { content } else { content.centeredTitle("Nowa wiadomość") }
    }
}

struct ChatView: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    /// Unfolded: the chat fills the right segment and carries its own header instead of a navigation bar.
    var embedded = false
    /// Unfolded: called when the conversation has been hidden or deleted, so the right segment can close it.
    var onLeave: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var confirmDelete = false
    @State private var picking = false
    @Environment(\.colorScheme) private var scheme
    /// The conversation whose messages this page is listening to.
    @State private var listening: String?
    @State private var draft = ""
    @State private var sending = false
    @State private var problem: String?

    private var messaging: Messaging { store.messaging }
    private var thread: MessageThread? { messaging.thread(with: person) }
    private var items: [ChatMessage] {
        guard let thread else { return [] }
        let cleared = thread.cleared
        return (messaging.messages[thread.id] ?? []).filter { item in
            guard let cleared, let created = item.created else { return true }
            return created > cleared
        }
    }
    private var friend: Bool { store.relation(to: person) == .friend }

    private enum Composer { case input, incoming, waiting, declined, closed }

    private var composer: Composer {
        if store.isBlocked(person) { return .closed }
        if let thread {
            switch thread.status {
            case "request":
                if thread.starter != store.viewer { return .incoming }
                return items.isEmpty ? .input : .waiting
            case "declined": return .declined
            default: return store.acceptsMessages(person) ? .input : .closed
            }
        }
        return store.canMessage(person) ? .input : .closed
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    // Not while the messages are still on their way: "start the conversation" would flash over an old one.
                    if thread == nil || (items.isEmpty && thread.map { messaging.messages[$0.id] != nil } == true) {
                        Text(friend ? LocalizedStringKey("Zacznij rozmowę.") : thread?.status == "open" ? LocalizedStringKey("Zacznij rozmowę.") : LocalizedStringKey("Ta osoba nie jest Twoim znajomym. Wiadomość trafi do jej próśb i zobaczy ją dopiero po akceptacji."))
                            .font(.footnote)
                            .foregroundStyle(Color.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 24)
                    }
                    if let thread, messaging.hasOlder(thread.id) {
                        LoadsMore(settle: .milliseconds(500)) {
                            let first = items.first?.id
                            await messaging.older(thread.id)
                            // The page grows upwards: what was being read stays where it was.
                            if let first, first != items.first?.id { proxy.scrollTo(first, anchor: .top) }
                        }
                    }
                    let list = items
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                        let previous = index > 0 ? list[index - 1] : nil
                        let next = index + 1 < list.count ? list[index + 1] : nil
                        VStack(spacing: 0) {
                            // The time stands above the first message and after every longer pause.
                            if let time = item.created, pause(previous, item) {
                                Text(groupTime(time)).font(.caption.weight(.medium))
                                    .foregroundStyle(Color.textSecondary)
                                    .padding(.top, previous == nil ? 4 : 18).padding(.bottom, 8)
                            }
                            Group {
                                if let gif = item.gif {
                                    SentGif(gif: gif)
                                        .frame(maxWidth: .infinity, alignment: item.from == store.viewer ? .trailing : .leading)
                                } else {
                                    Bubble(text: item.text, mine: item.from == store.viewer,
                                           last: next == nil || next?.from != item.from || pause(item, next))
                                }
                            }
                            .padding(.top, previous?.from == item.from ? 2 : 10)
                        }
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: items.last?.id) { _, id in
                if let id { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .bottom) } }
            }
            .onAppear { if let id = items.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
        }
        .background { if !embedded { Color.canvas.ignoresSafeArea() } }
        .softFooter { bottomBar }
        .safeAreaInset(edge: .top, spacing: 0) { if embedded { header } }
        .modifier(ChatChrome(embedded: embedded, person: person, name: store.name(person), menu: chatMenu))
        .choice("Usunąć rozmowę?",
                message: "Rozmowa zniknie tylko u Ciebie, a druga osoba zachowa swoją kopię. Nowa wiadomość od niej otworzy ją od początku.",
                isPresented: $confirmDelete) {
            Choice("Usuń rozmowę", nil, .destructive) { leave(delete: true) }
        }
        // Coming back from the profile of the person shows the page again without starting it anew, so the messages
        // are asked for every time it appears, not only the first time.
        .onAppear {
            listen()
            PushCenter.shared.openChat = person.id
        }
        .onChange(of: thread?.id) { _, _ in listen() }
        .onChange(of: thread?.updated, initial: true) { _, _ in
            if let thread, messaging.isUnread(thread) { messaging.markSeen(thread.id) }
        }
        .onDisappear {
            if let listening { messaging.close(listening) }
            listening = nil
            if PushCenter.shared.openChat == person.id { PushCenter.shared.openChat = nil }
        }
        .notice("Nie udało się wysłać", $problem)
        .sheet(isPresented: $picking) { GifPicker { send($0) }.optionSheet(scheme) }
        #if DEBUG
        .task { if ScreenTour.screen == "gifs" { try? await Task.sleep(for: .seconds(1)); picking = true } }
        #endif
    }

    /// True when a quarter of an hour or more lies between two messages, or there is nothing before.
    private func pause(_ first: ChatMessage?, _ second: ChatMessage?) -> Bool {
        guard let a = first?.created, let b = second?.created else { return first == nil }
        return b.timeIntervalSince(a) > 15 * 60
    }

    private func listen() {
        let id = thread?.id
        guard id != listening else { return }
        if let listening { messaging.close(listening) }
        if let id { messaging.open(id) }
        listening = id
    }

    /// The profile, hiding and deleting of this conversation, behind one button.
    private var chatMenu: some View {
        ChoiceMenu(pose: "chatmenu") {
            if let page = store.link(to: person) { Choice("Profil", "person.crop.circle") { openURL(page) } }
            if thread != nil {
                Choice("Ukryj rozmowę", "eye.slash") { leave(delete: false) }
                Choice("Usuń rozmowę", "trash", .destructive) { confirmDelete = true }
            }
        } label: {
            Image(systemName: "ellipsis").font(.body.weight(.semibold))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Opcje rozmowy")
    }

    private func leave(delete: Bool) {
        guard let id = thread?.id else { return }
        Task {
            do {
                if delete { try await messaging.delete(id) } else { try await messaging.hide(id) }
                if embedded { onLeave?() } else { dismiss() }
            } catch { problem = CloudFailure.describe(error) }
        }
    }

    /// The header of the right segment: who you write to, and the menu of the conversation.
    private var header: some View {
        HStack(spacing: 12) {
            Avatar(person: person, size: 36)
            VStack(alignment: .leading, spacing: 0) {
                PersonText(person: person, name: true).font(.subheadline.weight(.bold)).lineLimit(1)
                Text(store.nick(person)).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(1)
            }
            Spacer()
            chatMenu
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .background(Color.canvas.opacity(0.0001))
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 0.5) }
    }

    @ViewBuilder private var bottomBar: some View {
        VStack(spacing: 10) {
            switch composer {
            case .input:
                HStack(alignment: .bottom, spacing: 10) {
                    HStack(alignment: .bottom, spacing: 0) {
                        TextField("Napisz wiadomość", text: $draft, prompt: Text("Napisz wiadomość").foregroundStyle(Color.textHint), axis: .vertical)
                            .lineLimit(1...5)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                        // Not in a request: what a stranger sends first is words.
                        if Klipy.available, draft.isEmpty, friend || thread?.status == "open" {
                            GifButton { picking = true }.padding(.trailing, 4)
                        }
                    }
                        .liquidGlass(RoundedRectangle(cornerRadius: 21, style: .continuous))
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color.brand, in: Tile())
                            .opacity(canSend ? 1 : 0.4)
                    }
                    .disabled(!canSend)
                    .accessibilityLabel("Wyślij")
                }
            case .incoming:
                Text("\(store.name(person)) chce do Ciebie napisać. Odpowiedź będzie możliwa po akceptacji.")
                    .font(.footnote).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    Button("Akceptuj") { respond(true) }.buttonStyle(PrimaryButton())
                    Button("Odrzuć") { respond(false) }.buttonStyle(SoftButton())
                }
            case .waiting:
                note("Wiadomość czeka na akceptację. Kolejne napiszesz, gdy ją zaakceptuje.")
            case .declined:
                note(thread?.starter == store.viewer ? "Ta osoba nie przyjęła rozmowy." : "Rozmowa została odrzucona.")
            case .closed:
                note(store.isBlocked(person) ? "Ta osoba jest zablokowana." : "Ta osoba nie przyjmuje teraz wiadomości.")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.footnote).foregroundStyle(Color.textSecondary)
            .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 40)
    }

    private var canSend: Bool {
        !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = draft
        guard canSend else { return }
        sending = true
        draft = ""
        Task {
            defer { sending = false }
            do { try await messaging.send(text, to: person, friend: friend) }
            catch {
                draft = text
                problem = CloudFailure.describe(error)
            }
        }
    }

    private func send(_ gif: Gif) {
        guard !sending else { return }
        sending = true
        Task {
            defer { sending = false }
            do { try await messaging.send(Gif.word, gif: gif, to: person, friend: friend) }
            catch { problem = CloudFailure.describe(error) }
        }
    }

    private func respond(_ accept: Bool) {
        guard let id = thread?.id else { return }
        Task {
            do { try await messaging.respond(id, accept: accept) }
            catch { problem = CloudFailure.describe(error) }
        }
    }
}

/// A row of the list of people: a line only between two of them, from the name to the end of the row.
private struct PersonLine: ViewModifier {
    let first: Bool
    let last: Bool

    func body(content: Content) -> some View {
        content
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            .listRowSeparatorTint(Color.hairline)
            .listRowSeparator(first ? .hidden : .automatic, edges: .top)
            .listRowSeparator(last ? .hidden : .automatic, edges: .bottom)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 56 }
            .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] }
    }
}

/// Folded, the chat is a page with the name in the bar; unfolded, the right segment has its own header.
private struct ChatChrome<Items: View>: ViewModifier {
    let embedded: Bool
    let person: Person
    let name: String
    let menu: Items

    func body(content: Content) -> some View {
        if embedded {
            content
        } else {
            content
                .navigationTitle(name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    // Who it is with the picture; a tap opens the profile.
                    PageTitle {
                        NavigationLink(value: Route.profile(person)) {
                            HStack(spacing: 9) {
                                Avatar(person: person, size: 30)
                                Text(name)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .rail { menu }
        }
    }
}

/// One message. Messages one person sends in a row stand close together, and only the last of them has the small
/// corner that points at who wrote it.
private struct Bubble: View {
    let text: String
    let mine: Bool
    let last: Bool

    var body: some View {
        HStack(spacing: 0) {
            if mine { Spacer(minLength: 56) }
            Text(text)
                .font(.body)
                .foregroundStyle(mine ? Color.white : Color.textPrimary)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(mine ? Color.brand : Color.surface, in: shape)
                .textSelection(.enabled)
            if !mine { Spacer(minLength: 56) }
        }
    }

    private var shape: UnevenRoundedRectangle {
        let tail: CGFloat = last ? 6 : 20
        return UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: mine ? 20 : tail,
                                      bottomTrailingRadius: mine ? tail : 20, topTrailingRadius: 20, style: .continuous)
    }
}

/// The time above a group of messages: the hour today, the day and the hour before that.
private func groupTime(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) { return date.formatted(.dateTime.hour().minute()) }
    return date.formatted(.dateTime.day().month(.wide).hour().minute())
}
