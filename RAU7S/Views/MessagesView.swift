import SwiftUI

private func shortTime(_ date: Date) -> String {
    if Calendar.current.isDateInToday(date) { return date.formatted(.dateTime.hour().minute()) }
    return date.formatted(.dateTime.day().month(.abbreviated))
}

/// Private conversations. Messages from people who are not friends wait in "Prośby".
struct MessagesView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var showRequests = false

    private var messaging: Messaging { store.messaging }
    private var rows: [MessageThread] {
        (showRequests ? messaging.requests : messaging.conversations).filter { !store.isBlocked($0.other) }
    }

    var body: some View {
        VStack(spacing: 0) {
            tabs
            if rows.isEmpty {
                empty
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
        .background(NightBackdrop())
        .navigationTitle("Wiadomości")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: Route.newMessage) {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("Nowa wiadomość")
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 22) {
            tab("Rozmowy", selected: !showRequests, badge: 0) { showRequests = false }
            tab("Prośby", selected: showRequests, badge: messaging.requests.count) { showRequests = true }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func tab(_ title: String, selected: Bool, badge: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
                    if badge > 0 {
                        Text("\(badge)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Color.brand, in: Capsule())
                    }
                }
                Rectangle().fill(selected ? Color.ink : .clear).frame(height: 1.5)
            }
            .foregroundStyle(selected ? Color.ink : Color.textSecondary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var empty: some View {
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
                NavigationLink("Nowa wiadomość", value: Route.newMessage).buttonStyle(PrimaryButton())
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

    var body: some View {
        List(candidates, id: \.self) { person in
            NavigationLink(value: Route.chat(person)) {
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
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(Color.hairline)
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
        .background(NightBackdrop())
        .searchable(text: $search, prompt: "Szukaj osoby")
        .navigationTitle("Nowa wiadomość")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ChatView: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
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
        .background(NightBackdrop())
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .navigationTitle(store.name(person))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: Route.profile(person)) {
                    Image(systemName: "person.crop.circle")
                }
                .accessibilityLabel("Profil")
            }
        }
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
