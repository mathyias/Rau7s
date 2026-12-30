import FirebaseFirestore
import SwiftUI

struct AppNotification: Identifiable, Equatable {
    let id: String
    /// message, request, invite, accepted, comment, reply, like, mention or stamp.
    let type: String
    let from: Person?
    let post: String?
    let thread: String?
    let text: String
    let created: Date?
    let read: Bool
}

/// The signed-in user's notifications, written by Cloud Functions and only read here.
@MainActor
final class Notifications: ObservableObject {
    @Published private(set) var items: [AppNotification] = []

    private let me: Person
    private let db = Firestore.firestore()
    private var listener: ListenerRegistration?
    private var list = PagedList<AppNotification, DocumentSnapshot>()
    private var turning = false
    private static let page = 40
    var more: Bool { list.more }

    /// The newest notification that was there when the profile was last open. The number on the menu counts from it, the
    /// one on the bell until the list itself has been opened.
    @Published private var noticed: Date

    init(me: Person) {
        self.me = me
        noticed = UserDefaults.standard.object(forKey: "noticed-" + me.id) as? Date ?? .distantPast
    }

    var newCount: Int { unread.filter { ($0.created ?? .now) > noticed }.count }

    func notice() {
        guard newCount > 0, let newest = items.compactMap(\.created).max() else { return }
        noticed = newest
        UserDefaults.standard.set(newest, forKey: "noticed-" + me.id)
    }


    /// Messages have a count of their own on the messages tab, so they are not counted twice.
    private var unread: [AppNotification] { items.filter { !$0.read && $0.type != "message" && $0.type != "request" } }
    var unreadCount: Int { unread.count }

    private var collection: CollectionReference {
        db.collection("users").document(me.id).collection("notifications")
    }

    func start() {
        guard listener == nil else { return }
        listener = collection.order(by: "created", descending: true).limit(to: Self.page)
            .addSnapshotListener { [weak self] snapshot, _ in
                Task { @MainActor in
                    guard let self, let snapshot else { return }
                    self.list.follow(snapshot.documents.map(Self.read), full: snapshot.documents.count >= Self.page,
                                     last: snapshot.documents.last) { $0.created }
                    self.items = self.list.items
                }
            }
    }

    nonisolated private static func read(_ row: QueryDocumentSnapshot) -> AppNotification {
        let data = row.data(with: .estimate)
        return AppNotification(
            id: row.documentID, type: data["type"] as? String ?? "",
            from: (data["from"] as? String).map { Person(rawValue: $0) },
            post: data["post"] as? String, thread: data["thread"] as? String,
            text: data["text"] as? String ?? "",
            created: (data["created"] as? Timestamp)?.dateValue(),
            read: data["read"] as? Bool ?? false
        )
    }

    func older() async {
        guard list.more, let cursor = list.cursor, !turning else { return }
        turning = true
        defer { turning = false }
        guard let page = try? await collection.order(by: "created", descending: true).start(afterDocument: cursor)
            .limit(to: Self.page).getDocuments() else { return }
        list.append(page.documents.map(Self.read), full: page.documents.count >= Self.page, last: page.documents.last)
        items = list.items
    }

    func stop() {
        listener?.remove()
        listener = nil
    }

    func markAllRead() {
        let unread = items.filter { !$0.read }
        guard !unread.isEmpty else { return }
        let batch = db.batch()
        for item in unread { batch.updateData(["read": true], forDocument: collection.document(item.id)) }
        Task { try? await batch.commit() }
    }

    func remove(_ id: String) {
        list.remove(id)
        items = list.items
        Task { try? await collection.document(id).delete() }
    }
}

struct NotificationsView: View {
    @EnvironmentObject private var store: SocialStore

    /// Conversations have a tab and a count of their own, so they are not repeated here.
    private var items: [AppNotification] {
        store.notifications.items.filter { item in
            item.type != "message" && item.type != "request" && !(item.from.map { store.isBlocked($0) } ?? false)
        }
    }

    private var groups: [(day: Date, items: [AppNotification])] {
        let days = Dictionary(grouping: items) { Calendar.current.startOfDay(for: $0.created ?? Date()) }
        return days.keys.sorted(by: >).map { (day: $0, items: days[$0] ?? []) }
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return String(localized: "Dzisiaj") }
        if Calendar.current.isDateInYesterday(day) { return String(localized: "Wczoraj") }
        return day.formatted(.dateTime.day().month(.wide))
    }

    /// People who asked to be friends and wait for my answer, and people I asked who have not answered yet.
    private var incoming: [Person] { store.people.filter { store.relation(to: $0) == .incoming && !store.isBlocked($0) } }
    private var sent: [Person] { store.people.filter { store.relation(to: $0) == .sent && !store.isBlocked($0) } }

    var body: some View {
        List {
            if !incoming.isEmpty || !sent.isEmpty {
                Section {
                    ForEach(incoming, id: \.self) { person in pending(person, incoming: true) }
                    ForEach(sent, id: \.self) { person in pending(person, incoming: false) }
                } header: {
                    Text("Oczekujące na potwierdzenie").font(.footnote.weight(.semibold)).foregroundStyle(Color.textSecondary).textCase(nil)
                }
            }
            ForEach(groups, id: \.day) { group in
                Section {
                    ForEach(group.items) { item in
                        Group {
                            if let route = route(item) { NavigationLink(value: route) { row(item) } } else { row(item) }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(Color.hairline)
                    }
                    .onDelete { offsets in
                        for index in offsets { store.notifications.remove(group.items[index].id) }
                    }
                } header: {
                    Text(dayTitle(group.day)).font(.footnote.weight(.semibold)).foregroundStyle(Color.textSecondary).textCase(nil)
                }
            }
            if store.notifications.more {
                LoadsMore { await store.notifications.older() }
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if items.isEmpty && !store.notifications.more && incoming.isEmpty && sent.isEmpty {
                ContentUnavailableView("Brak powiadomień", systemImage: "bell",
                                       description: Text("Polubienia, komentarze i zaproszenia pojawią się tutaj."))
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .centeredTitle("Powiadomienia")
        // Those that arrive while the list is open are read as well.
        .onChange(of: store.notifications.unreadCount, initial: true) { store.notifications.markAllRead() }
    }

    /// A friend request that has not been settled: mine to answer, or waiting for the other person.
    private func pending(_ person: Person, incoming: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: Route.profile(person)) {
                HStack(spacing: 12) {
                    Avatar(person: person, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.name(person)).font(.subheadline.weight(.bold)).lineLimit(1)
                        Text(incoming ? LocalizedStringKey("Chce być Twoim znajomym") : LocalizedStringKey("Czeka na potwierdzenie"))
                            .font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(1)
                    }
                }
            }
            // Under the person, in line with the name: beside it they left the name no room on the folded screen.
            HStack(spacing: 8) {
                if incoming {
                    Button("Akceptuj") { store.setRelation(.friend, to: person) }
                        .buttonStyle(PrimaryButton())
                    Button("Odrzuć") { store.setRelation(.stranger, to: person) }
                        .buttonStyle(SoftButton())
                } else {
                    Button("Cofnij") { store.setRelation(.stranger, to: person) }
                        .buttonStyle(SoftButton())
                        .accessibilityLabel("Cofnij zaproszenie")
                }
            }
            .padding(.leading, 56)
        }
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(Color.hairline)
        .padding(.vertical, 2)
    }

    private func route(_ item: AppNotification) -> Route? {
        switch item.type {
        case "login", "sign": return .security
        case "verified", "verifyno", "verifyend": return .verification
        case "held", "restored": return item.post.map { Route.post($0) }
        default: break
        }
        guard let from = item.from else { return nil }
        switch item.type {
        case "message", "request": return .chat(from)
        case "comment", "reply": return item.post.map { Route.comments($0) } ?? Route.profile(from)
        case "mention": return item.post.map { Route.post($0) } ?? Route.profile(from)
        case "like", "stamp", "joint", "joined", "challenge", "takeover": return item.post.map { Route.post($0) } ?? Route.profile(from)
        default: return .profile(from)
        }
    }

    private func title(_ item: AppNotification) -> String {
        let who = item.from.map { store.nick($0) } ?? String(localized: "Ktoś")
        switch item.type {
        case "message": return String(localized: "Wiadomość od \(who)")
        case "request": return String(localized: "Prośba o rozmowę od \(who)")
        case "invite": return String(localized: "Zaproszenie od \(who)")
        case "accepted": return String(localized: "Zaproszenie przyjęte: \(who)")
        case "comment": return String(localized: "Komentarz od \(who)")
        case "reply": return String(localized: "Odpowiedź od \(who)")
        case "like": return String(localized: "Polubienie od \(who)")
        case "stamp": return String(localized: "Reakcja na klatkę od \(who)")
        case "joint": return String(localized: "Wspólny moment: \(who) czeka na Twoje zdjęcie")
        case "joined": return String(localized: "\(who) dodaje zdjęcie do wspólnego momentu")
        case "challenge": return String(localized: "\(who) trenduje Twój post")
        case "takeover": return String(localized: "\(who) przejmuje 1. miejsce w trendzie")
        case "mention": return String(localized: "Oznaczenie od \(who)")
        case "login": return String(localized: "Nowe logowanie na Twoje konto")
        case "sign": return String(localized: "Twój znak się zmienił")
        case "verified": return String(localized: "Masz znaczek weryfikacji")
        case "verifyno": return String(localized: "Weryfikacja nie przeszła")
        case "verifyend": return String(localized: "Znaczek jest wyłączony")
        case "held": return String(localized: "Twój post jest ukryty")
        case "restored": return String(localized: "Twój post znów jest widoczny")
        case "removed": return String(localized: "Usunęliśmy Twój post")
        case "reportheld", "reportdone": return String(localized: "Twoje zgłoszenie")
        default: return who
        }
    }

    /// What we ourselves say, without a person: a sign on a tile and the words that go with it.
    private func ours(_ item: AppNotification) -> (sign: String, words: String)? {
        switch item.type {
        case "login":
            // "iPhone · DE", as the server writes it.
            var parts = item.text.components(separatedBy: " · ")
            if parts.count > 1, let code = parts.last, let place = Locale.current.localizedString(forRegionCode: code) { parts[parts.count - 1] = place }
            return ("iphone", parts.joined(separator: " · ") + "\n" + String(localized: "To nie Ty? Wyloguj inne urządzenia i zmień hasło."))
        case "sign": return ("envelope", String(localized: "Zrobiło to wsparcie. Nowy zobaczysz w Bezpieczeństwie."))
        case "verified": return ("checkmark.square", String(localized: "Sprawdziliśmy Twoje konto. Znaczek widać już w całej apce."))
        case "verifyno": return ("xmark.square", String(localized: "Zobacz dlaczego. Możesz poprosić jeszcze raz."))
        case "verifyend": return ("checkmark.square", String(localized: "Jest częścią Trendy+. Wróci, gdy odnowisz subskrypcję."))
        case "held": return ("eye.slash", String(localized: "Sprawdzamy zgłoszenie. Damy znać najpóźniej za 30 dni."))
        case "restored": return ("checkmark", String(localized: "Sprawdziliśmy zgłoszenie. Wszystko w porządku."))
        case "removed": return ("trash", String(localized: "Łamał zasady Trendy. Odwołasz się w Ustawieniach → Pomoc."))
        case "reportheld": return ("hourglass", String(localized: "Sprawa jest trudniejsza. Odpowiemy najpóźniej za 30 dni."))
        case "reportdone": return ("checkmark", String(localized: "Sprawdziliśmy je. Dziękujemy."))
        default: return nil
        }
    }

    private func row(_ item: AppNotification) -> some View {
        HStack(spacing: 12) {
            if let from = item.from {
                Avatar(person: from, size: 44)
            } else if let sign = ours(item)?.sign {
                Image(systemName: sign).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.textPrimary)
                    .frame(width: 44, height: 44).background(Color.ink.opacity(0.08), in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title(item)).font(.subheadline.weight(item.read ? .regular : .semibold))
                if let words = ours(item)?.words {
                    Text(verbatim: words).font(.footnote).foregroundStyle(Color.textSecondary)
                } else if !item.text.isEmpty {
                    Text(item.text).font(.footnote).foregroundStyle(Color.textSecondary).lineLimit(2)
                }
                if let created = item.created {
                    Text(created.formatted(.relative(presentation: .named)))
                        .font(.caption).foregroundStyle(Color.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if let id = item.post, let post = store.library.post(id) {
                Photo(url: store.preview(post), maxSide: 160)
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
            }
            if !item.read {
                Circle().fill(Color.brand).frame(width: 9, height: 9).accessibilityLabel("Nowe")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
