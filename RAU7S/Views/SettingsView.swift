import FirebaseAuth
import SwiftUI
import UIKit

/// A coloured tile with an icon, like the rows of the system settings.
private struct SettingsTile: View {
    let icon: String
    let color: Color

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// One line of a settings list: icon, title, optional explanation and optional value on the right.
private struct SettingsRow: View {
    let icon: String
    let title: LocalizedStringKey
    var detail: LocalizedStringKey? = nil
    var value: String? = nil
    var color: Color = .gray

    var body: some View {
        HStack(spacing: 12) {
            SettingsTile(icon: icon, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(Color.textSecondary)
                }
            }
            if let value {
                Spacer(minLength: 8)
                Text(value).foregroundStyle(Color.textSecondary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    /// The common look of every settings page.
    func settingsPage(_ title: LocalizedStringKey, maxWidth: CGFloat = 720) -> some View {
        self
            .scrollContentBackground(.hidden)
            // On a wide screen a list does not run edge to edge: it keeps a readable width in the middle.
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .background(NightBackdrop())
            .centeredTitle(title)
            .tint(Color.brand)
    }
}

private var appVersion: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
    let build = info?["CFBundleVersion"] as? String ?? "1"
    return "\(short) (\(build))"
}

/// The start of the settings: who you are, then a short list of areas, each on its own page.
struct SettingsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var store: SocialStore
    @State private var signingOut = false
    @State private var message: String?

    private var profileEditor: some View {
        let me = store.viewer
        return ProfileEditor(name: store.name(me), handle: String(store.handle(me).dropFirst()),
                             bio: store.bio(me), avatarPostID: store.avatarPostID(me))
    }

    /// Everything below the person: the areas, help, sign out.
    @ViewBuilder private var areas: some View {
        Section {
            NavigationLink { AccountSettings() } label: {
                SettingsRow(icon: "person.crop.circle", title: "Konto", detail: "Dane, hasło, usunięcie konta", color: .blue)
            }
            NavigationLink { PrivacySettings() } label: {
                SettingsRow(icon: "lock.shield", title: "Prywatność", detail: "Zaproszenia, wiadomości, zablokowani", color: .green)
            }
            NavigationLink { NotificationSettings() } label: {
                SettingsRow(icon: "bell.badge", title: "Powiadomienia", color: .red)
            }
            NavigationLink { AppearanceSettings() } label: {
                SettingsRow(icon: "circle.lefthalf.filled", title: "Wygląd", detail: "Jasny, ciemny lub automatyczny", color: .indigo)
            }
        }
        .listRowBackground(Color.surface)
        Section {
            NavigationLink { HelpCenter() } label: {
                SettingsRow(icon: "questionmark.circle", title: "Centrum pomocy", detail: "Pytania i odpowiedzi", color: .orange)
            }
            NavigationLink { AboutView() } label: {
                SettingsRow(icon: "info.circle", title: "O aplikacji", value: appVersion, color: .gray)
            }
        }
        .listRowBackground(Color.surface)
        Section {
            Button("Wyloguj się", role: .destructive) { signingOut = true }
        }
        .listRowBackground(Color.surface)
    }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= 630 {
                // Unfolded: two flat segments. The person on the left, the areas on the right.
                TwoSegments(leftWidth: min(340, proxy.size.width * 0.32)) {
                    NavigationLink { profileEditor } label: {
                        VStack(spacing: 10) {
                            Avatar(person: store.viewer, size: 96)
                            Text(store.name(store.viewer)).font(.title3.weight(.semibold))
                            Text(store.nick(store.viewer)).font(.subheadline).foregroundStyle(Color.textSecondary)
                            Text("Edytuj profil i zdjęcie").font(.footnote.weight(.semibold)).foregroundStyle(Color.brand)
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 36).padding(.horizontal, 18)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } right: {
                    List { areas }
                        .scrollContentBackground(.hidden)
                }
            } else {
                List {
                    Section {
                        NavigationLink { profileEditor } label: {
                            HStack(spacing: 14) {
                                Avatar(person: store.viewer, size: 56)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.name(store.viewer)).font(.headline)
                                    Text(store.nick(store.viewer)).font(.subheadline).foregroundStyle(Color.textSecondary)
                                    Text("Edytuj profil i zdjęcie").font(.caption).foregroundStyle(Color.brand)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listRowBackground(Color.surface)
                    areas
                }
                .scrollContentBackground(.hidden)
            }
        }
        .settingsPage("Ustawienia", maxWidth: .infinity)
        .confirmationDialog("Wylogować się z konta?", isPresented: $signingOut, titleVisibility: .visible) {
            Button("Wyloguj się", role: .destructive) {
                Task {
                    do { try await session.signOut() } catch { message = error.localizedDescription }
                }
            }
            Button("Anuluj", role: .cancel) {}
        }
        .alert("Ustawienia", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }
}

/// Sign-in data, password and deleting the account.
private struct AccountSettings: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var store: SocialStore
    @State private var message: String?
    @State private var sendingReset = false
    @State private var deleting = false
    @State private var deletingNow = false

    private var email: String { Auth.auth().currentUser?.email ?? "" }

    private var nameDetail: LocalizedStringKey {
        if let unlock = store.handleUnlocks {
            return "Nazwę użytkownika zmienisz od \(unlock.formatted(date: .long, time: .omitted))."
        }
        return "Nazwę zmienisz w każdej chwili, nazwę użytkownika raz na 30 dni."
    }

    var body: some View {
        List {
            Section {
                NavigationLink {
                    let me = store.viewer
                    ProfileEditor(name: store.name(me), handle: String(store.handle(me).dropFirst()),
                                  bio: store.bio(me), avatarPostID: store.avatarPostID(me))
                } label: {
                    SettingsRow(icon: "person.crop.circle", title: "Edytuj profil i zdjęcie",
                                detail: "Zdjęcie, nazwa i opis", color: .blue)
                }
                SettingsRow(icon: "textformat", title: "Nazwa", detail: nameDetail,
                            value: store.name(store.viewer), color: .indigo)
                SettingsRow(icon: "at", title: "Uchwyt", value: store.nick(store.viewer), color: .purple)
                if !email.isEmpty { SettingsRow(icon: "envelope", title: "E-mail", value: email, color: .teal) }
            } header: { Text("Dane") }
            .listRowBackground(Color.surface)
            Section {
                Button {
                    Task { await resetPassword() }
                } label: {
                    HStack {
                        SettingsRow(icon: "key", title: "Zmień hasło", detail: "Wyślemy link na Twój e-mail.", color: .orange)
                        if sendingReset { RaulsLoader() }
                    }
                }
                .disabled(email.isEmpty || sendingReset)
            } header: { Text("Bezpieczeństwo") }
            .listRowBackground(Color.surface)
            Section {
                Button("Usuń konto", role: .destructive) { deleting = true }
                    .disabled(deletingNow)
            } footer: {
                Text("Usunięcie konta kasuje Twoje zdjęcia i nagrania RAULS, komentarze, znajomych i wiadomości. Tego nie można cofnąć.")
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Konto")
        .confirmationDialog("Usunąć konto na stałe?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Usuń konto i wszystkie dane", role: .destructive) {
                deletingNow = true
                Task {
                    defer { deletingNow = false }
                    do { try await session.deleteAccount() }
                    catch { message = error.localizedDescription }
                }
            }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text("Zdjęcia, nagrania RAULS, komentarze, znajomi i wiadomości zostaną skasowane.")
        }
        .alert("Konto", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func resetPassword() async {
        sendingReset = true
        defer { sendingReset = false }
        do {
            try await session.reset(email: email)
            message = String(localized: "Wysłaliśmy link do zmiany hasła na \(email).")
        } catch {
            message = error.localizedDescription
        }
    }
}

/// Who may invite and write, who is blocked, and what is visible to whom.
/// Light, dark or automatic. The language needs no setting: the app always uses the iPhone's language.
private struct AppearanceSettings: View {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system.rawValue

    var body: some View {
        List {
            Section {
                ForEach(Appearance.allCases) { item in
                    Button {
                        appearance = item.rawValue
                    } label: {
                        HStack(spacing: 12) {
                            SettingsTile(icon: item.symbol, color: item == .light ? .orange : item == .dark ? .indigo : .gray)
                            Text(item.title).foregroundStyle(Color.textPrimary)
                            Spacer()
                            if appearance == item.rawValue {
                                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.brand)
                            }
                        }
                    }
                }
            } footer: {
                Text("Automatyczny zmienia wygląd razem z iPhone'em.")
            }
            .listRowBackground(Color.surface)
            Section {
                Button("Zmień język w ustawieniach iPhone'a") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } footer: {
                Text("RAULS zawsze używa języka ustawionego w iPhonie.")
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Wygląd")
    }
}

private struct PrivacySettings: View {
    @EnvironmentObject private var store: SocialStore
    @State private var saving = false
    @State private var message: String?

    private var everyone: Bool { store.acceptsInvites(store.viewer) }

    var body: some View {
        List {
            Section {
                Picker(selection: Binding(
                    get: { everyone }, set: { setInvites($0) }
                )) {
                    Text("Wszyscy").tag(true)
                    Text("Nikt").tag(false)
                } label: {
                    SettingsRow(icon: "person.badge.plus", title: "Kto może Cię zapraszać", color: .green)
                }
                .disabled(saving)
                Picker(selection: Binding(
                    get: { store.messagesPolicy }, set: { setMessages($0) }
                )) {
                    Text("Wszyscy").tag("everyone")
                    Text("Znajomi").tag("friends")
                    Text("Nikt").tag("nobody")
                } label: {
                    SettingsRow(icon: "bubble.left", title: "Kto może do Ciebie pisać",
                                detail: "Wiadomości od osób spoza znajomych trafiają do próśb.", color: .teal)
                }
                .disabled(saving)
            } header: { Text("Kontakt") }
            .listRowBackground(Color.surface)
            Section {
                NavigationLink {
                    BlockedView()
                } label: {
                    SettingsRow(icon: "nosign", title: "Zablokowani",
                                value: store.blockedPeople.isEmpty ? nil : "\(store.blockedPeople.count)", color: .red)
                }
            } header: { Text("Blokowanie") }
            .listRowBackground(Color.surface)
            Section {
                SettingsRow(icon: "photo", title: "Zdjęcie główne", detail: "Widzą je wszyscy.", color: .blue)
                SettingsRow(icon: "play.square.stack", title: "Nagranie RAULS",
                            detail: "Tylko znajomi, po obustronnej akceptacji zaproszenia.", color: .purple)
                SettingsRow(icon: "person.fill.xmark", title: "Usunięcie znajomego",
                            detail: "Od razu odbiera mu dostęp do nagrań RAULS.", color: .orange)
            } header: { Text("Kto co widzi") } footer: {
                Text("Nagrania RAULS nie można wyłączyć ani usunąć osobno od zdjęcia.")
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Prywatność")
        .alert("Prywatność", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func setMessages(_ policy: String) {
        saving = true
        Task {
            defer { saving = false }
            do { try await store.setMessages(policy) }
            catch { message = error.localizedDescription }
        }
    }

    private func setInvites(_ value: Bool) {
        saving = true
        Task {
            defer { saving = false }
            do { try await store.setInvites(everyone: value) }
            catch { message = error.localizedDescription }
        }
    }
}

private struct NotificationSettings: View {
    @ObservedObject private var push = PushCenter.shared
    @AppStorage(PushCenter.momentKey) private var moments = true

    var body: some View {
        List {
            if push.allowed {
                Section {
                    Toggle(isOn: $moments) {
                        SettingsRow(icon: "sun.max", title: "Moment dnia", detail: "Raz dziennie, o innej porze.", color: .orange)
                    }
                }
                .listRowBackground(Color.surface)
                .onChange(of: moments) { _, _ in Task { await push.scheduleMoments() } }
            }
            Section {
                if push.allowed {
                    SettingsRow(icon: "bell.badge", title: "Powiadomienia", value: String(localized: "Włączone"), color: .red)
                } else if push.status == .denied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        SettingsRow(icon: "bell.slash", title: "Powiadomienia",
                                    detail: "Wyłączone w ustawieniach iPhone'a. Stuknij, aby je otworzyć.", color: .red)
                    }
                } else {
                    Button { Task { await push.enable() } } label: {
                        SettingsRow(icon: "bell", title: "Włącz powiadomienia",
                                    detail: "Wiadomości, zaproszenia, komentarze i polubienia.", color: .red)
                    }
                }
            } footer: {
                Text("Dostaniesz powiadomienie, gdy ktoś do Ciebie napisze, zaprosi Cię, skomentuje lub polubi Twoje zdjęcie albo Cię oznaczy.")
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Powiadomienia")
        .task { await push.refresh() }
    }
}

/// Answers to the questions people ask most.
private struct HelpCenter: View {
    private struct Question: Identifiable {
        let id = UUID()
        let title: LocalizedStringKey
        let answer: LocalizedStringKey
    }

    private let sections: [(LocalizedStringKey, [Question])] = [
        ("Momenty RAULS", [
            Question(title: "Czym jest RAULS?",
                     answer: "Aparat nagrywa półtorej sekundy przed zdjęciem i półtorej po nim, a przy filmie dwie i pół sekundy przed i po, bez dźwięku. Nagrania nie da się edytować. Pokazuje, co naprawdę działo się wokół ujęcia. Starsze posty mają zamiast nagrania pięć klatek."),
            Question(title: "Jak obejrzeć moment?",
                     answer: "Przytrzymaj zdjęcie albo film w feedzie lub stuknij logo RAULS przy autorze. Film zobaczysz w dłuższej wersji, razem z chwilą przed nim i po nim. Pasek pokazuje, która część właśnie leci i ile jeszcze zostało. Działa przy Twoich postach i postach znajomych."),
            Question(title: "Co to jest Moment dnia?",
                     answer: "Raz dziennie wszyscy dostają sygnał w tej samej chwili, każdego dnia o innej porze. Zdjęcie opublikowane w ciągu dwóch godzin trafia do Momentu dnia, który widzisz po stuknięciu słońca nad feedem."),
            Question(title: "Co to jest Wspólny moment?",
                     answer: "Przy publikacji wybierz znajomego. Dostanie powiadomienie i ma 15 minut na swoje zdjęcie. Oba pokażą się w jednym poście. Nagranie RAULS każdego zdjęcia widzą tylko znajomi jego autora."),
            Question(title: "Kto widzi nagranie RAULS?",
                     answer: "Tylko Ty i znajomi, którzy zaakceptowali zaproszenie. Pozostali widzą wyłącznie zdjęcie główne. Gdy usuniesz znajomego, od razu traci dostęp do nagrań."),
            Question(title: "Czy mogę dodać zdjęcie z galerii?",
                     answer: "Nie. Każde zdjęcie powstaje w aparacie RAULS, bo tylko wtedy ma chwilę sprzed i po."),
            Question(title: "Czy mogę usunąć nagranie RAULS albo go nie publikować?",
                     answer: "Nie. Nagranie jest częścią zdjęcia. Możesz usunąć cały post razem z nagraniem."),
            Question(title: "Jak publikuje się w tle?",
                     answer: "Po stuknięciu „Opublikuj” aparat się zamyka, a wysyłka trwa dalej. Postęp widać obok zakładek feedu i w aktywności na żywo na ekranie blokady.")
        ]),
        ("Znajomi i wiadomości", [
            Question(title: "Jak dodać znajomego?",
                     answer: "Wejdź w Odkrywaj, wyszukaj osobę i stuknij „Zaproś”. Gdy zaakceptuje, zobaczycie nawzajem swoje momenty RAULS."),
            Question(title: "Jak oznaczyć znajomego?",
                     answer: "Wpisz @ w opisie, komentarzu albo opisie profilu i wybierz osobę z podpowiedzi. Oznaczenie jest podświetlone, a stuknięcie otwiera profil."),
            Question(title: "Dlaczego nie mogę napisać do tej osoby?",
                     answer: "Osoba mogła ograniczyć wiadomości do znajomych albo je wyłączyć. Wiadomość do osoby spoza znajomych trafia najpierw do jej próśb."),
            Question(title: "Jak zablokować kogoś?",
                     answer: "Wejdź na profil osoby, stuknij „…” i wybierz „Zablokuj”. Zablokowane osoby znajdziesz w Ustawieniach → Prywatność → Zablokowani.")
        ]),
        ("Zgłaszanie i bezpieczeństwo", [
            Question(title: "Jak zgłosić post?",
                     answer: "Stuknij „…” przy poście, wybierz „Zgłoś post” i podaj powód. Zgłoszenie jest anonimowe, a post znika z Twojego feedu."),
            Question(title: "Co się dzieje ze zgłoszeniem?",
                     answer: "Trafia do zespołu, który je sprawdza. Posty łamiące zasady są usuwane.")
        ]),
        ("Konto", [
            Question(title: "Jak zmienić nazwę lub zdjęcie profilowe?",
                     answer: "Ustawienia → Edytuj profil. Nazwę profilu zmienisz w każdej chwili, a nazwę użytkownika raz na 30 dni. Zdjęcie profilowe wybierasz z galerii albo ze swoich postów i możesz je przyciąć."),
            Question(title: "Jak zmienić hasło?",
                     answer: "Ustawienia → Konto → Zmień hasło. Wyślemy link na Twój e-mail."),
            Question(title: "Jak usunąć konto?",
                     answer: "Ustawienia → Konto → Usuń konto. Zdjęcia, nagrania RAULS, komentarze, znajomi i wiadomości zostaną skasowane. Tego nie można cofnąć."),
            Question(title: "Powiadomienia nie przychodzą.",
                     answer: "Sprawdź Ustawienia → Powiadomienia w RAULS oraz ustawienia iPhone'a: Ustawienia → RAULS → Powiadomienia. Upewnij się też, że tryb skupienia ich nie wycisza.")
        ])
    ]

    var body: some View {
        List {
            ForEach(Array(sections.enumerated()), id: \.offset) { _, group in
                Section(group.0) {
                    ForEach(group.1) { question in
                        DisclosureGroup {
                            Text(question.answer)
                                .font(.subheadline)
                                .foregroundStyle(Color.textSecondary)
                                .padding(.vertical, 4)
                        } label: {
                            Text(question.title).font(.subheadline.weight(.medium))
                        }
                    }
                }
                .listRowBackground(Color.surface)
            }
            Section {
                NavigationLink {
                    SupportForm()
                } label: {
                    SettingsRow(icon: "envelope.fill", title: "Napisz do wsparcia", value: nil, color: Color.brand)
                }
            } footer: {
                Text("Nie znalazłeś odpowiedzi? Zespół odpowie na Twój e-mail.")
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Centrum pomocy")
    }
}

/// A short form that reaches the support team's back office.
private struct SupportForm: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var subject = ""
    @State private var message = ""
    @State private var sending = false
    @State private var sent = false

    private var valid: Bool {
        !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        List {
            if sent {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(Color.brand)
                        Text("Dziękujemy, wiadomość dotarła do zespołu.").font(.headline)
                        Text("Odpowiemy na adres e-mail przypisany do Twojego konta.")
                            .font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                }
                .listRowBackground(Color.surface)
            } else {
                Section("Temat") {
                    TextField("Czego dotyczy sprawa?", text: $subject)
                        .onChange(of: subject) { _, value in if value.count > 100 { subject = String(value.prefix(100)) } }
                }
                .listRowBackground(Color.surface)
                Section {
                    TextField("Opisz problem", text: $message, axis: .vertical)
                        .lineLimit(5...12)
                        .onChange(of: message) { _, value in if value.count > 2000 { message = String(value.prefix(2000)) } }
                } header: {
                    Text("Wiadomość")
                } footer: {
                    Text("\(message.count)/2000. Odpowiemy e-mailem na adres przypisany do Twojego konta.")
                }
                .listRowBackground(Color.surface)
                Section {
                    Button {
                        sending = true
                        Task {
                            let ok = await store.sendSupport(subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
                                                             message: message.trimmingCharacters(in: .whitespacesAndNewlines))
                            sending = false
                            if ok { sent = true }
                        }
                    } label: {
                        HStack {
                            Text("Wyślij do zespołu").font(.body.weight(.semibold))
                            if sending { Spacer(); RaulsLoader() }
                        }
                    }
                    .disabled(!valid || sending)
                }
                .listRowBackground(Color.surface)
            }
        }
        .settingsPage("Napisz do wsparcia")
    }
}

private struct AboutView: View {
    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Wordmark().frame(width: 120, height: 30).foregroundStyle(Color.textPrimary)
                    Text("Zdjęcia z chwilą sprzed i po.")
                        .font(.subheadline).foregroundStyle(Color.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
            }
            Section {
                SettingsRow(icon: "app.badge", title: "Wersja", value: appVersion, color: .gray)
            }
            .listRowBackground(Color.surface)
            // What the licence of the songs asks for: who made them, the licence, and what was changed.
            Section("Muzyka") {
                Text("Piosenki: Josh Woodward, licencja Creative Commons BY 4.0. W postach gra 15-sekundowy fragment, z wyrównaną głośnością.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary)
                Link("joshwoodward.com", destination: URL(string: "https://www.joshwoodward.com")!)
                Link("Licencja CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
            }
            .listRowBackground(Color.surface)
            Section("Zasady społeczności") {
                Text("Szanuj innych: bez nękania, nienawiści i spamu. Publikuj tylko zdjęcia, do których masz prawo. Nie oznaczaj osób, które sobie tego nie życzą. Posty łamiące zasady usuwamy, a konta po powtarzających się naruszeniach blokujemy.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("O aplikacji")
    }
}

/// People the viewer blocked, with a way back.
struct BlockedView: View {
    @EnvironmentObject private var store: SocialStore

    var body: some View {
        List(store.blockedPeople, id: \.self) { person in
            HStack(spacing: 12) {
                Avatar(person: person, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.name(person)).font(.subheadline.weight(.semibold))
                    Text(store.nick(person)).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Odblokuj") {
                    Task { try? await store.setBlocked(person, false) }
                }
                .buttonStyle(SoftButton())
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if store.blockedPeople.isEmpty {
                ContentUnavailableView("Nikogo nie zablokowano", systemImage: "nosign",
                                       description: Text("Zablokowane osoby nie mogą Cię zapraszać ani pisać, a ich posty nie pokazują się w feedzie."))
            }
        }
        .background(NightBackdrop())
        .centeredTitle("Zablokowani")
    }
}
