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
    @EnvironmentObject private var store: SocialStore
    @State private var showRequests = false
    @State private var pane = Pane.none

    private var messaging: Messaging { store.messaging }
    private var rows: [MessageThread] {
        (showRequests ? messaging.requests : messaging.conversations).filter { !store.isBlocked($0.other) }
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= 630 {
                TwoSegments(leftWidth: min(380, proxy.size.width * 0.38)) {
                    VStack(spacing: 0) {
                        HStack {
                            Text("Wiadomości").font(.title3.weight(.bold))
                            Spacer()
                            Button { pane = .new } label: {
                                Image(systemName: "square.and.pencil").font(.title3)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .accessibilityLabel("Nowa wiadomość")
                        }
                        .padding(.leading, 20).padding(.trailing, 6).padding(.top, 8)
                        tabs
                        if rows.isEmpty {
                            empty(compact: true)
                        } else {
                            List(rows) { thread in
                                Button { pane = .chat(thread.other) } label: { ThreadRow(thread: thread) }
                                    .buttonStyle(.plain)
                                    .listRowBackground(pane == .chat(thread.other) ? Color.ink.opacity(0.10) : Color.clear)
                                    .listRowSeparatorTint(Color.hairline)
                            }
                            .listStyle(.plain)
                            .scrollContentBackground(.hidden)
                        }
                    }
                } right: {
                    detail
                }
            } else {
                narrow
            }
        }
        .background(NightBackdrop())
        .centeredTitle("Wiadomości")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: Route.newMessage) {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("Nowa wiadomość")
            }
        }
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
                Button("Nowa wiadomość") { pane = .new }
                    .buttonStyle(PrimaryButton()).padding(.top, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .new:
            NewMessageView(embedded: true) { person in pane = .chat(person) }
        case .chat(let person):
            ChatView(person: person, embedded: true).id(person)
        }
    }

    private var narrow: some View {
        VStack(spacing: 0) {
            tabs
            if rows.isEmpty {
                empty(compact: false)
            } else {
                List(rows) { thread in
                    NavigationLink(value: Route.chat(thread.other)) {
                        ThreadRow(thread: thread)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Color.hairline)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            tab("Rozmowy", selected: !showRequests, badge: 0) { showRequests = false }
            tab("Prośby", selected: showRequests, badge: messaging.requests.count) { showRequests = true }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8).padding(.bottom, 6)
    }

    /// The same pills as "Dla Ciebie / Znajomi" and the filters in Odkrywaj.
    private func tab(_ title: String, selected: Bool, badge: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(LocalizedStringKey(title)).font(.subheadline.weight(.semibold))
                if badge > 0 {
                    Text("\(badge)")
                        .font(.caption2.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Color.brand, in: Capsule())
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 34)
            .foregroundStyle(selected ? Color.canvas : Color.textPrimary)
            .background(selected ? Color.textPrimary : Color.surface, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func empty(compact: Bool) -> some View {
        if showRequests {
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
            } actions: {
                if compact {
                    Button("Nowa wiadomość") { pane = .new }.buttonStyle(PrimaryButton())
                } else {
                    NavigationLink("Nowa wiadomość", value: Route.newMessage).buttonStyle(PrimaryButton())
                }
            }
        }
    }
}

private struct ThreadRow: View {
    @EnvironmentObject private var store: SocialStore
    let thread: MessageThread

    private var unread: Bool { store.messaging.isUnread(thread) }
    private var mine: Bool { thread.lastFrom == store.viewer }

    var body: some View {
        HStack(spacing: 12) {
            Avatar(person: thread.other, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(store.name(thread.other))
                        .font(.subheadline.weight(unread ? .bold : .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let updated = thread.updated {
                        Text(shortTime(updated)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text((mine ? String(localized: "Ty: ") : "") + thread.last)
                    .font(.footnote)
                    .foregroundStyle(unread ? Color.ink : Color.textSecondary)
                    .lineLimit(1)
                if thread.status == "request" && thread.starter == store.viewer {
                    Text("Czeka na akceptację").font(.caption2).foregroundStyle(.secondary)
                } else if thread.status == "declined" {
                    Text("Odrzucona").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if unread {
                Circle().fill(Color.brand).frame(width: 10, height: 10)
                    .accessibilityLabel("Nieprzeczytana")
            }
        }
        .padding(.vertical, 6)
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
                Text(store.name(person)).font(.subheadline.weight(.semibold))
                Text(store.handle(person)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if store.relation(to: person) != .friend {
                Text("Prośba").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if embedded {
                HStack {
                    Text("Nowa wiadomość").font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 52)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 0.5) }
            }
            SearchField(text: $search, prompt: "Szukaj osoby")
                .padding(.horizontal, 16).padding(.vertical, 10)
            List(candidates, id: \.self) { person in
                if let pick {
                    Button { pick(person) } label: { row(person) }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(Color.hairline)
                } else {
                    NavigationLink(value: Route.chat(person)) { row(person) }
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(Color.hairline)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .overlay {
                if candidates.isEmpty {
                    ContentUnavailableView(query.isEmpty ? LocalizedStringKey("Brak osób") : LocalizedStringKey("Brak wyników"),
                                           systemImage: "person.crop.circle.badge.questionmark",
                                           description: Text("Spróbuj innej nazwy lub nazwy użytkownika."))
                }
            }
        }
        .background { if !embedded { NightBackdrop() } }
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
    @State private var draft = ""
    @State private var sending = false
    @State private var problem: String?

    private var messaging: Messaging { store.messaging }
    private var thread: MessageThread? { messaging.thread(with: person) }
    private var items: [ChatMessage] { thread.flatMap { messaging.messages[$0.id] } ?? [] }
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
                LazyVStack(spacing: 6) {
                    if thread == nil || items.isEmpty {
                        Text(friend ? LocalizedStringKey("Zacznij rozmowę.") : LocalizedStringKey("Ta osoba nie jest Twoim znajomym. Wiadomość trafi do jej próśb i zobaczy ją dopiero po akceptacji."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 24)
                    }
                    ForEach(items) { item in
                        Bubble(text: item.text, mine: item.from == store.viewer).id(item.id)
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
        .background { if !embedded { NightBackdrop() } }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .safeAreaInset(edge: .top, spacing: 0) { if embedded { header } }
        .modifier(ChatChrome(embedded: embedded, person: person, name: store.name(person)))
        .onChange(of: thread?.id, initial: true) { old, new in
            if let old { messaging.close(old) }
            if let new { messaging.open(new) }
        }
        .onChange(of: thread?.updated, initial: true) { _, _ in
            if let thread, messaging.isUnread(thread) { messaging.markSeen(thread.id) }
        }
        .onDisappear { if let id = thread?.id { messaging.close(id) } }
        .alert("Nie udało się wysłać", isPresented: Binding(
            get: { problem != nil }, set: { if !$0 { problem = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    /// The header of the right segment: who you write to, and a way to their profile.
    private var header: some View {
        HStack(spacing: 12) {
            Avatar(person: person, size: 36)
            VStack(alignment: .leading, spacing: 0) {
                Text(store.name(person)).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(store.handle(person)).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(1)
            }
            Spacer()
            NavigationLink(value: Route.profile(person)) {
                Image(systemName: "person.crop.circle").font(.title3)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Profil")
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
                    TextField("Napisz wiadomość", text: $draft, axis: .vertical)
                        .lineLimit(1...5)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.hairline) }
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color.brand, in: Circle())
                            .opacity(canSend ? 1 : 0.4)
                    }
                    .disabled(!canSend)
                    .accessibilityLabel("Wyślij")
                }
            case .incoming:
                Text("\(store.name(person)) chce do Ciebie napisać. Odpowiedź będzie możliwa po akceptacji.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    Button("Akceptuj") { respond(true) }.buttonStyle(PrimaryButton())
                    Button("Odrzuć") { respond(false) }.buttonStyle(SoftButton())
                }
            case .waiting:
                note("Wiadomość czeka na akceptację. Kolejne napiszesz, gdy ją zaakceptuje.")
            case .declined:
                note(thread?.starter == store.viewer ? "Ta osoba nie przyjęła rozmowy." : "Odrzuciłeś tę rozmowę.")
            case .closed:
                note(store.isBlocked(person) ? "Zablokowałeś tę osobę." : "Ta osoba nie przyjmuje teraz wiadomości.")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.canvas)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 0.5) }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary)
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

    private func respond(_ accept: Bool) {
        guard let id = thread?.id else { return }
        Task {
            do { try await messaging.respond(id, accept: accept) }
            catch { problem = CloudFailure.describe(error) }
        }
    }
}

/// Folded, the chat is a page with the name in the bar; unfolded, the right segment has its own header.
private struct ChatChrome: ViewModifier {
    let embedded: Bool
    let person: Person
    let name: String

    func body(content: Content) -> some View {
        if embedded {
            content
        } else {
            content
                .centeredTitle(verbatim: name)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        NavigationLink(value: Route.profile(person)) {
                            Image(systemName: "person.crop.circle")
                        }
                        .accessibilityLabel("Profil")
                    }
                }
        }
    }
}

private struct Bubble: View {
    let text: String
    let mine: Bool

    var body: some View {
        HStack {
            if mine { Spacer(minLength: 56) }
            Text(text)
                .font(.body)
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(mine ? Color.brand : Color.surface,
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .textSelection(.enabled)
            if !mine { Spacer(minLength: 56) }
        }
    }
}
