import FirebaseAuth
import SwiftUI
import UIKit

/// The sign of a row on a small tile.
private struct SettingsTile: View {
    let icon: String

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.textPrimary)
            .frame(width: 34, height: 34)
            .background(Color.ink.opacity(0.08), in: Tile())
            .accessibilityHidden(true)
    }
}

/// One line of a settings list: icon, title, optional explanation and optional value on the right.
struct SettingsRow: View {
    let icon: String
    let title: LocalizedStringKey
    var detail: LocalizedStringKey? = nil
    var value: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            SettingsTile(icon: icon)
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

extension View {
    /// The common look of every settings page.
    func settingsPage(_ title: LocalizedStringResource, maxWidth: CGFloat = 720) -> some View {
        settingsLook(title, maxWidth).backTile().tint(Color.brand)
    }

    /// With buttons of its own. They have to be set before the way back, or they would lie on it.
    func settingsPage<Tiles: View>(_ title: LocalizedStringResource, maxWidth: CGFloat = 720, @ViewBuilder tiles: @escaping () -> Tiles) -> some View {
        settingsLook(title, maxWidth).rail(tiles).backTile().tint(Color.brand)
    }

    private func settingsLook(_ title: LocalizedStringResource, _ maxWidth: CGFloat) -> some View {
        self
            .scrollContentBackground(.hidden)
            // On a wide screen a list does not run edge to edge: it keeps a readable width in the middle.
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .background(Color.canvas.ignoresSafeArea())
            .centeredTitle(title)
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
    @ObservedObject private var plus = TrendyPlus.shared
    @State private var signingOut = false
    @State private var message: String?

    /// Everything below the person: the areas, help, sign out.
    @ViewBuilder private var areas: some View {
        if plus.offered || plus.active || plus.badges || store.verified(store.viewer) != nil {
            Section {
                if plus.offered || plus.active {
                    NavigationLink { PlusPage().backTile() } label: {
                        SettingsRow(icon: "plus", title: "Trendy+", detail: plus.active ? "Masz Trendy+" : "Feed bez reklam i znaczek")
                    }
                }
                if plus.badges || store.verified(store.viewer) != nil {
                    NavigationLink { VerificationPage() } label: {
                        SettingsRow(icon: "checkmark.square", title: "Weryfikacja", detail: store.verified(store.viewer) == nil ? "Poproś o znaczek" : "Masz znaczek")
                    }
                }
            }
            .listRowBackground(Color.surface)
        }
        Section {
            NavigationLink { AccountSettings() } label: {
                SettingsRow(icon: "person.crop.circle", title: "Konto", detail: "Nick i e-mail")
            }
            NavigationLink(value: Route.activity(.all)) {
                SettingsRow(icon: "chart.bar", title: "Aktywność", detail: "Czas, polubienia, komentarze i historia")
            }
            NavigationLink { SecuritySettings() } label: {
                SettingsRow(icon: "key", title: "Bezpieczeństwo", detail: "Klucz dostępu, hasło i urządzenia")
            }
            NavigationLink { PrivacySettings() } label: {
                SettingsRow(icon: "lock.shield", title: "Prywatność", detail: "Kto może Cię zapraszać i pisać")
            }
            NavigationLink { NotificationSettings() } label: {
                SettingsRow(icon: "bell.badge", title: "Powiadomienia", detail: "Co ma przychodzić i kiedy")
            }
            NavigationLink { AppearanceSettings() } label: {
                SettingsRow(icon: "circle.lefthalf.filled", title: "Wygląd", detail: "Jasny, ciemny lub automatyczny")
            }
        }
        .listRowBackground(Color.surface)
        Section {
            NavigationLink { GuidePage() } label: {
                SettingsRow(icon: "chart.bar.fill", title: "Tak działa Trendy")
            }
            NavigationLink { HelpCenter() } label: {
                SettingsRow(icon: "questionmark.circle", title: "Pomoc", detail: "Odpowiedzi i kontakt")
            }
            NavigationLink { AboutView() } label: {
                SettingsRow(icon: "info.circle", title: "O aplikacji", value: appVersion)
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
                    VStack(spacing: 10) {
                        Avatar(person: store.viewer, size: 96)
                        PersonText(person: store.viewer, name: true).font(.heading(20)).multilineTextAlignment(.center)
                        Text(store.nick(store.viewer)).font(.subheadline).foregroundStyle(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 36).padding(.horizontal, 18)
                } right: {
                    List { areas }
                        .scrollContentBackground(.hidden)
                        .padding(.leading, 20)
                }
            } else {
                List {
                    // Whose settings these are. The picture and the name are changed on the profile.
                    Section {
                        HStack(spacing: 14) {
                            Avatar(person: store.viewer, size: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                PersonText(person: store.viewer, name: true).font(.heading(17)).lineLimit(1).minimumScaleFactor(0.7)
                                Text(store.nick(store.viewer)).font(.subheadline).foregroundStyle(Color.textSecondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .listRowBackground(Color.clear)
                    areas
                }
                .scrollContentBackground(.hidden)
            }
        }
        .settingsPage("Ustawienia", maxWidth: .infinity)
        .choice("Wylogować się z konta?", isPresented: $signingOut) {
            Choice("Wyloguj się", nil, .destructive) {
                Task {
                    do { try await session.signOut() } catch { message = error.localizedDescription }
                }
            }
        }
        .notice("Ustawienia", $message)
    }
}

/// The nick, what the person signs in with, and deleting the account.
struct AccountSettings: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var store: SocialStore
    @State private var message: String?
    @State private var deleting = false
    @State private var deletingNow = false

    private var email: String { Auth.auth().currentUser?.email ?? "" }

    var body: some View {
        List {
            Section {
                NavigationLink { NickEditor(nick: String(store.handle(store.viewer).dropFirst())) } label: {
                    SettingsRow(icon: "at", title: "Nick", value: store.nick(store.viewer))
                }
                if !email.isEmpty {
                    if AppSession.hasPassword {
                        NavigationLink { EmailEditor(current: email) } label: { SettingsRow(icon: "envelope", title: "E-mail", value: email) }
                    } else {
                        SettingsRow(icon: "envelope", title: "E-mail", value: email)
                    }
                }
            }
            .listRowBackground(Color.surface)
            Section {
                Button("Usuń konto", role: .destructive) { deleting = true }
                    .disabled(deletingNow)
            } footer: {
                Text("Usunięcie konta kasuje Twoje zdjęcia i filmy, komentarze, znajomych i wiadomości. Tego nie można cofnąć.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Konto")
        .choice("Usunąć konto na stałe?", message: "Zdjęcia, filmy, komentarze, znajomi i wiadomości zostaną skasowane.",
                isPresented: $deleting) {
            Choice("Usuń konto i wszystkie dane", nil, .destructive) {
                deletingNow = true
                Task {
                    defer { deletingNow = false }
                    do { try await session.deleteAccount() }
                    catch { message = error.localizedDescription }
                }
            }
        }
        .notice("Konto", $message)
    }
}

/// A new address for signing in. The link goes to it, so that nobody ends up with one that is not theirs.
private struct EmailEditor: View {
    let current: String
    @EnvironmentObject private var session: AppSession
    @State private var email = ""
    @State private var password = ""
    @State private var saving = false
    @State private var message: String?

    private var address: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool {
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts.contains(where: \.isEmpty) && !address.contains(where: \.isWhitespace) && address != current && !password.isEmpty
    }

    var body: some View {
        List {
            Section {
                TextField("Nowy e-mail", text: $email, prompt: Text("Nowy e-mail").foregroundStyle(Color.textHint))
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Obecne hasło", text: $password, prompt: Text("Obecne hasło").foregroundStyle(Color.textHint)).textContentType(.password)
            } footer: {
                Text("Teraz: \(current). Wyślemy link na nowy adres. Zmieni się, gdy go otworzysz.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
            .disabled(saving)
        }
        .settingsPage("E-mail") {
            if saving { RailBusy() } else {
                Button(action: save) { RailLabel("Zapisz", "checkmark") }.disabled(!valid)
            }
        }
        .notice("E-mail", $message)
    }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            do {
                try await session.change(email: address, password: password)
                message = String(localized: "Wysłaliśmy link na \(address). Otwórz go, a potem zaloguj się nowym adresem.")
                password = ""
            } catch { message = error.localizedDescription }
        }
    }
}

/// Who can get into the account: passkeys, the password, other devices.
struct SecuritySettings: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.authorizationController) private var authorization
    @State private var keys: [Passkeys.Key]?
    @State private var adding = false
    @State private var removing: Passkeys.Key?
    @State private var sendingReset = false
    @State private var leaving = false
    @State private var leavingNow = false
    @State private var message: String?
    @State private var code: AccountServer.Code?
    @State private var logins: [AccountServer.Login] = []

    private var email: String { Auth.auth().currentUser?.email ?? "" }

    var body: some View {
        List {
            Section {
                ForEach(keys ?? []) { key in
                    HStack {
                        SettingsRow(icon: "person.badge.key", title: "\(key.name)", detail: detail(key))
                        Spacer(minLength: 8)
                        Button { removing = key } label: {
                            Image(systemName: "trash").foregroundStyle(Color.textSecondary).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Usuń klucz dostępu")
                    }
                }
                Button(action: add) {
                    HStack {
                        SettingsRow(icon: Biometry.symbol, title: "Dodaj klucz dostępu")
                        if adding { Spacer(); TrendyLoader() }
                    }
                }
                .disabled(adding)
            } header: { Text("Klucz dostępu").foregroundStyle(Color.textSecondary) } footer: {
                Text(Biometry.name.map { LocalizedStringKey("\($0) zamiast hasła. Klucza nie da się podejrzeć ani wyłudzić, a na Twoich urządzeniach Apple jest od razu.") }
                     ?? LocalizedStringKey("Logujesz się bez hasła. Klucza nie da się podejrzeć ani wyłudzić, a na Twoich urządzeniach Apple jest od razu.")).foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
            if AppSession.hasPassword {
                Section {
                    Button { Task { await resetPassword() } } label: {
                        HStack {
                            SettingsRow(icon: "key", title: "Zmień hasło", detail: "Wyślemy link na Twój e-mail.")
                            if sendingReset { Spacer(); TrendyLoader() }
                        }
                    }
                    .disabled(email.isEmpty || sendingReset)
                }
                .listRowBackground(Color.surface)
            }
            if let code, code.on, let sign = MailSign(code.code) {
                Section {
                    sign.padding(.vertical, 10)
                } header: { Text("Twój znak").foregroundStyle(Color.textSecondary) } footer: {
                    Text("Te same kreski i kropki są w każdym mailu od nas na Twoje konto. Jeśli są inne albo ich nie ma, ktoś się podszywa: niczego nie klikaj. Znak zmienia tylko wsparcie, na Twoją prośbę.").foregroundStyle(Color.textSecondary)
                }
                .listRowBackground(Color.surface)
            }
            if !logins.isEmpty {
                Section {
                    ForEach(logins) { login in
                        SettingsRow(icon: "iphone", title: "\([login.model, login.system].filter { !$0.isEmpty }.joined(separator: ", "))",
                                    detail: "\([login.place, login.date.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }.joined(separator: " · "))")
                    }
                } header: { Text("Gdzie używasz konta").foregroundStyle(Color.textSecondary) } footer: {
                    Text("O nowym urządzeniu od razu dajemy Ci znać. Kraj jest przybliżony, bo wynika z sieci.").foregroundStyle(Color.textSecondary)
                }
                .listRowBackground(Color.surface)
            }
            Section {
                Button { leaving = true } label: {
                    HStack {
                        SettingsRow(icon: "iphone.slash", title: "Wyloguj inne urządzenia")
                        if leavingNow { Spacer(); TrendyLoader() }
                    }
                }
                .disabled(leavingNow)
            } footer: { Text("Zrób to, gdy zgubisz telefon albo ktoś mógł poznać Twoje hasło. Tutaj zostaniesz zalogowany.").foregroundStyle(Color.textSecondary) }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Bezpieczeństwo")
        .task { await load() }
        .choice("Usunąć klucz dostępu?", message: "Nie zalogujesz się już nim do Trendy. Usuń go też w aplikacji Hasła na iPhonie.",
                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            if let key = removing {
                Choice("Usuń klucz dostępu", nil, .destructive) {
                    Task {
                        do { try await Passkeys.remove(key); keys?.removeAll { $0 == key } }
                        catch { message = error.localizedDescription }
                    }
                }
            }
        }
        .choice("Wylogować inne urządzenia?", message: "Trzeba będzie się na nich zalogować od nowa. Mogą działać jeszcze do godziny.",
                isPresented: $leaving) {
            Choice("Wyloguj inne urządzenia", nil, .destructive) {
                leavingNow = true
                Task {
                    defer { leavingNow = false }
                    do {
                        try await Passkeys.signOutOthers()
                        logins = (try? await AccountServer.logins()) ?? logins
                        message = String(localized: "Inne urządzenia zostały wylogowane.")
                    } catch { message = error.localizedDescription }
                }
            }
        }
        .notice("Bezpieczeństwo", $message)
    }

    private func detail(_ key: Passkeys.Key) -> LocalizedStringKey {
        let added = key.added.formatted(date: .abbreviated, time: .omitted)
        guard let last = key.last?.formatted(date: .abbreviated, time: .omitted) else { return "Dodano \(added)" }
        return "Dodano \(added), użyto \(last)"
    }

    private func load() async {
        #if DEBUG
        if ScreenTour.screen == "security" {
            code = .init(code: "LDMWSLDMS4", on: true)
            logins = [.init(id: "a", model: "iPhone", system: "iOS 27.0", country: "PL", last: 1_798_300_000_000),
                      .init(id: "b", model: "iPad", system: "iOS 27.0", country: "DE", last: 1_798_000_000_000)]
            keys = [Passkeys.Key(id: "tour", name: "iPhone", created: 1_797_000_000_000, used: 1_798_000_000_000)]
            return
        }
        #endif
        async let found = try? await Passkeys.list()
        async let mine = try? await AccountServer.code()
        async let places = try? await AccountServer.logins()
        if let found = await found { keys = found }
        if let mine = await mine { code = mine }
        if let places = await places { logins = places }
    }

    private func add() {
        adding = true
        Task {
            defer { adding = false }
            do {
                guard try await Passkeys.add(with: authorization) else { return }
                await load()
                message = String(localized: "Gotowe. Następnym razem zalogujesz się kluczem dostępu.")
            } catch { message = error.localizedDescription }
        }
    }

    private func resetPassword() async {
        sendingReset = true
        defer { sendingReset = false }
        do {
            try await session.reset(email: email)
            message = String(localized: "Wysłaliśmy link do zmiany hasła na \(email).")
        } catch { message = error.localizedDescription }
    }
}

/// The nick on a page of its own. It changes once in 30 days, so the page says from when.
struct NickEditor: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var nick: String
    @State private var saving = false
    @State private var error: String?

    init(nick: String) { _nick = State(initialValue: nick) }

    private var checked: Bool { store.verified(store.viewer) == "yes" }
    private var locked: Bool { checked || store.handleUnlocks != nil }
    private var changed: Bool { "@" + normalizedHandle(nick) != store.handle(store.viewer) }

    var body: some View {
        List {
            Section {
                TextField("Nick", text: $nick, prompt: Text("Nick").foregroundStyle(Color.textHint))
                    .font(.body)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .disabled(locked || saving)
                    .foregroundStyle(locked ? Color.textSecondary : Color.textPrimary)
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if checked {
                        Label("Twoje konto jest zweryfikowane. Żeby zmienić nazwę lub nick, napisz do wsparcia.", systemImage: "lock")
                    } else if let unlock = store.handleUnlocks {
                        Label("Następna zmiana od \(unlock.formatted(date: .long, time: .omitted)).", systemImage: "lock")
                    }
                    Text("Po nicku ludzie Cię znajdują i oznaczają. Zmienisz go raz na 30 dni. Użyj do 30 znaków: liter a–z, cyfr, kropek i podkreśleń.")
                }.foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Nick") {
            if saving {
                RailBusy()
            } else {
                Button(action: save) { RailLabel("Zapisz", "checkmark") }.disabled(locked || !changed)
            }
        }
        .notice("Nie udało się zmienić nicku", $error)
    }

    private func save() {
        let new = normalizedHandle(nick), me = store.viewer
        guard !saving else { return }
        guard validCloudHandle(new) else {
            error = String(localized: "Użyj od 1 do 30 liter a–z, cyfr, kropek lub podkreśleń.")
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                // Everything else on the profile stays as it is.
                try await store.updateProfile(name: store.name(me), handle: new, bio: store.bio(me),
                                              avatarPostID: store.avatarPostID(me),
                                              keepAvatarFile: store.avatarFile(me) != nil && store.avatarPostID(me) == nil)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

/// Light, dark or automatic. The language needs no setting: the app always uses the iPhone's language.
struct AppearanceSettings: View {
    /// The page keeps the choice itself and writes it down: read back from the settings while the whole app was changing its
    /// colours, the mark stayed on the old one.
    @State private var chosen = Appearance(rawValue: UserDefaults.standard.string(forKey: Appearance.storageKey) ?? "") ?? .system

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    ForEach(Appearance.allCases) { item in choice(item) }
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Automatyczny zmienia wygląd razem z iPhone'em.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            Section {
                Button("Zmień język w ustawieniach iPhone'a") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } footer: {
                Text("Trendy zawsze używa języka ustawionego w iPhonie.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Wygląd")
        .sensoryFeedback(.selection, trigger: chosen)
    }

    /// A small page of the app in that look; the chosen one has a frame and a tick.
    private func choice(_ item: Appearance) -> some View {
        let on = chosen == item
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            chosen = item
            UserDefaults.standard.set(item.rawValue, forKey: Appearance.storageKey)
        } label: {
            VStack(spacing: 10) {
                HStack(spacing: 0) {
                    if item != .dark { sample(paper: .white, ink: .black) }
                    if item != .light { sample(paper: .black, ink: .white) }
                }
                .frame(height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.ink.opacity(0.18), lineWidth: 1) }
                Text(item.title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(Color.textPrimary)
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.title3)
                    .foregroundStyle(on ? Color.brand : Color.textSecondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color.surface, in: shape)
            .overlay { shape.strokeBorder(on ? Color.brand : .clear, lineWidth: 2) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(item.title))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func sample(paper: Color, ink: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(ink.opacity(0.22)).frame(height: 42)
            Capsule().fill(ink.opacity(0.75)).frame(height: 5)
            HStack(spacing: 5) {
                Capsule().fill(ink.opacity(0.35)).frame(height: 5)
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.brand).frame(width: 12, height: 12)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(paper)
    }
}

/// Who may invite and write, who is blocked, and what is visible to whom.
struct PrivacySettings: View {
    @EnvironmentObject private var store: SocialStore
    @State private var saving = false
    @State private var message: String?

    /// What the switch was moved to, until it is confirmed.
    @State private var closing = false
    @State private var opening = false

    private var everyone: Bool { store.acceptsInvites(store.viewer) }
    private var watchers: String { store.isPrivate && store.friendsPolicy == "everyone" ? "friends" : store.friendsPolicy }
    private var writers: String { store.messagesPolicy }

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { store.isPrivate }, set: { if $0 { closing = true } else { opening = true } })) {
                    SettingsRow(icon: "lock", title: "Konto prywatne")
                }
                .tint(Color.brand)
                .disabled(saving)
                .choice("Włączyć konto prywatne?",
                        message: "Twoje posty zobaczą tylko znajomi, także te już dodane. Znikną z trendów, a Ty nie będziesz trendować cudzych postów.",
                        isPresented: $closing) {
                    Choice("Włącz") { setPrivate(true) }
                }
                ChoiceMenu {
                    if !store.isPrivate { Choice("Wszyscy", "globe", watchers == "everyone" ? .chosen : .plain) { setFriends("everyone") } }
                    Choice("Znajomi", "person.2.fill", watchers == "friends" ? .chosen : .plain) { setFriends("friends") }
                    Choice("Tylko ja", "lock.fill", watchers == "nobody" ? .chosen : .plain) { setFriends("nobody") }
                } label: {
                    SettingsRow(icon: "person.2", title: "Kto widzi Twoich znajomych",
                                value: watchers == "everyone" ? String(localized: "Wszyscy")
                                    : watchers == "friends" ? String(localized: "Znajomi") : String(localized: "Tylko ja"))
                }
                .foregroundStyle(Color.textPrimary)
                .disabled(saving)
                .choice("Wyłączyć konto prywatne?", message: "Wszystkie Twoje posty, także dodane wcześniej, zobaczą wszyscy.",
                        isPresented: $opening) {
                    Choice("Wyłącz") { setPrivate(false) }
                }
            } header: { Text("Twoje konto").foregroundStyle(Color.textSecondary) } footer: {
                Text("Na koncie prywatnym inni widzą tylko zdjęcie profilowe, nazwę, nick i opis. Komentarze zostawione pod publicznymi postami dalej widzą wszyscy.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
            Section {
                ChoiceMenu {
                    Choice("Wszyscy", "globe", everyone ? .chosen : .plain) { setInvites(true) }
                    Choice("Nikt", "nosign", everyone ? .plain : .chosen) { setInvites(false) }
                } label: {
                    SettingsRow(icon: "person.badge.plus", title: "Kto może Cię zapraszać",
                                value: everyone ? String(localized: "Wszyscy") : String(localized: "Nikt"))
                }
                .foregroundStyle(Color.textPrimary)
                .disabled(saving)
                ChoiceMenu(pose: "privacymenu") {
                    Choice("Wszyscy", "globe", writers == "everyone" ? .chosen : .plain) { setMessages("everyone") }
                    Choice("Znajomi", "person.2.fill", writers == "friends" ? .chosen : .plain) { setMessages("friends") }
                    Choice("Nikt", "nosign", writers == "nobody" ? .chosen : .plain) { setMessages("nobody") }
                } label: {
                    SettingsRow(icon: "bubble.left", title: "Kto może do Ciebie pisać",
                                detail: "Wiadomości od osób spoza znajomych trafiają do próśb.",
                                value: writers == "everyone" ? String(localized: "Wszyscy")
                                    : writers == "friends" ? String(localized: "Znajomi") : String(localized: "Nikt"))
                }
                .foregroundStyle(Color.textPrimary)
                .disabled(saving)
            } header: { Text("Kontakt").foregroundStyle(Color.textSecondary) }
            .listRowBackground(Color.surface)
            Section {
                NavigationLink {
                    BlockedView()
                } label: {
                    SettingsRow(icon: "nosign", title: "Zablokowani",
                                value: store.blockedPeople.isEmpty ? nil : "\(store.blockedPeople.count)")
                }
            } header: { Text("Blokowanie").foregroundStyle(Color.textSecondary) }
            .listRowBackground(Color.surface)
            Section {
                if store.isPrivate {
                    SettingsRow(icon: "person.2", title: "Posty", detail: "Widzą je tylko Twoi znajomi.")
                } else {
                    SettingsRow(icon: "globe", title: "Posty i trendy", detail: "Widzą je wszyscy. Każdy może je trendować.")
                }
                SettingsRow(icon: "bookmark", title: "Zapisane posty", detail: "Widzisz je tylko Ty.")
            } header: { Text("Kto co widzi").foregroundStyle(Color.textSecondary) }
            .listRowBackground(Color.surface)
            Section {
                Toggle(isOn: Binding(get: { store.suited }, set: { store.setSuited($0) })) {
                    SettingsRow(icon: "sparkles", title: "Dopasuj do mnie")
                }
                .tint(Color.brand)
            } header: { Text("Dla Ciebie").foregroundStyle(Color.textSecondary) } footer: {
                Text("Feed układa się według tego, co oglądasz najdłużej, lubisz, komentujesz i wyszukujesz. Czasem pokaże też kogoś z dalszego miejsca w trendzie. Ta historia zostaje na tym telefonie. Po wyłączeniu znika, a posty idą od najnowszych.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Prywatność")
        .notice("Prywatność", $message)
    }

    private func setMessages(_ policy: String) {
        saving = true
        Task {
            defer { saving = false }
            do { try await store.setMessages(policy) }
            catch { message = error.localizedDescription }
        }
    }

    private func setPrivate(_ value: Bool) {
        saving = true
        Task {
            defer { saving = false }
            do { try await store.setPrivate(value) }
            catch { message = error.localizedDescription }
        }
    }

    private func setFriends(_ policy: String) {
        saving = true
        Task {
            defer { saving = false }
            do { try await store.setFriendsPolicy(policy) }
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

/// Whether the phone may ring at all, and then what for.
struct NotificationSettings: View {
    @ObservedObject private var push = PushCenter.shared
    @StateObject private var choices = PushChoices()

    var body: some View {
        List {
            permission
            Group {
                Section {
                    kind(.challenge, "flame", "Ktoś trenduje Twój post")
                    kind(.takeover, "trophy", "Tracisz 1. miejsce w trendzie")
                    kind(.likes, "heart", "Polubienia")
                    kind(.comments, "text.bubble", "Komentarze")
                    kind(.replies, "arrowshape.turn.up.left", "Odpowiedzi na komentarze")
                    kind(.mentions, "at", "Oznaczenia")
                } header: { Text("Posty i trendy").foregroundStyle(Color.textSecondary) }
                Section {
                    kind(.friendposts, "photo", "Nowe posty znajomych")
                    kind(.invites, "person.badge.plus", "Zaproszenia do znajomych")
                    kind(.accepted, "person.2", "Przyjęte zaproszenia")
                } header: { Text("Znajomi").foregroundStyle(Color.textSecondary) }
                Section {
                    kind(.messages, "bubble.left", "Nowe wiadomości")
                    kind(.requests, "tray", "Prośby o rozmowę")
                } header: { Text("Wiadomości").foregroundStyle(Color.textSecondary) }
                Section {
                    toggle("person.crop.circle.badge.checkmark", "Tylko od znajomych", detail: "Polubienia, komentarze i oznaczenia",
                           on: choices.values.friendsOnly) { value in choices.change { $0.friendsOnly = value } }
                    toggle("eye", "Pokazuj treść", detail: "Tekst wiadomości i komentarzy na zablokowanym ekranie",
                           on: choices.values.preview) { value in choices.change { $0.preview = value } }
                    toggle("speaker.wave.2", "Dźwięk", on: choices.values.sound) { value in choices.change { $0.sound = value } }
                } header: { Text("Jak przychodzą").foregroundStyle(Color.textSecondary) }
                rest
            }
            .listRowBackground(Color.surface)
            // Without the permission of the phone nothing comes, whatever is chosen here.
            .disabled(!choices.loaded || !allowed)
            .opacity(allowed ? 1 : 0.45)
            Section {
                Button { open(UIApplication.openNotificationSettingsURLString) } label: {
                    SettingsRow(icon: "gearshape", title: "Ustawienia iPhone'a", detail: "Banery, zablokowany ekran i plakietki")
                }
                .foregroundStyle(Color.textPrimary)
            } footer: {
                Text("To, co wyłączysz, nadal znajdziesz na liście powiadomień w profilu.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Powiadomienia")
        .notice("Nie udało się zapisać zmian", $choices.problem)
        .task { await push.refresh() }
        .onAppear { choices.start() }
        .onDisappear { choices.stop() }
    }

    private var allowed: Bool {
        #if DEBUG
        if ScreenTour.screen != nil { return true }
        #endif
        return push.allowed
    }

    @ViewBuilder private var permission: some View {
        Section {
            if allowed {
                ChoiceMenu(pose: "pushmenu") {
                    if choices.values.paused != nil {
                        Choice("Wznów teraz", "play.fill", .chosen) { choices.change { $0.paused = nil } }
                    }
                    Choice("Na godzinę", "clock") { pause(until: Date().addingTimeInterval(3600)) }
                    Choice("Na 8 godzin", "moon.fill") { pause(until: Date().addingTimeInterval(8 * 3600)) }
                    Choice("Do jutra rana", "sunrise.fill") { pause(until: tomorrow) }
                } label: {
                    if let paused = choices.values.paused {
                        SettingsRow(icon: "bell.slash", title: "Wstrzymane",
                                    value: String(localized: "do \(paused.formatted(date: .omitted, time: .shortened))"))
                    } else {
                        SettingsRow(icon: "bell.badge", title: "Wstrzymaj powiadomienia", value: String(localized: "Włączone"))
                    }
                }
                .foregroundStyle(Color.textPrimary)
                .disabled(!choices.loaded)
            } else if push.status == .denied {
                Button { open(UIApplication.openSettingsURLString) } label: {
                    SettingsRow(icon: "bell.slash", title: "Powiadomienia",
                                detail: "Wyłączone w ustawieniach iPhone'a. Stuknij, aby je otworzyć.")
                }
            } else {
                Button { Task { await push.enable() } } label: {
                    SettingsRow(icon: "bell", title: "Włącz powiadomienia", detail: "Potem wybierzesz, które chcesz dostawać.")
                }
            }
        }
        .listRowBackground(Color.surface)
    }

    /// The hours in which nothing comes.
    private var rest: some View {
        Section {
            toggle("moon", "Cisza nocna", on: choices.values.quiet) { value in choices.change { $0.quiet = value } }
            if choices.values.quiet {
                hours("Od", "moon.zzz", now: choices.values.from, [20, 21, 22, 23, 0, 1]) { value in choices.change { $0.from = value } }
                hours("Do", "sun.max", now: choices.values.to, [5, 6, 7, 8, 9, 10]) { value in choices.change { $0.to = value } }
            }
        } header: { Text("Cisza nocna").foregroundStyle(Color.textSecondary) } footer: {
            Text("W tych godzinach nic nie przychodzi. Rano wszystko czeka na liście w aplikacji.").foregroundStyle(Color.textSecondary)
        }
    }

    private func hours(_ title: LocalizedStringKey, _ symbol: String, now: Int, _ list: [Int], set: @escaping (Int) -> Void) -> some View {
        ChoiceMenu {
            for hour in list {
                Choice(LocalizedStringResource(stringLiteral: clock(hour * 60)), nil, now == hour * 60 ? .chosen : .plain) { set(hour * 60) }
            }
        } label: {
            SettingsRow(icon: symbol, title: title, value: clock(now))
        }
        .foregroundStyle(Color.textPrimary)
    }

    private func clock(_ minutes: Int) -> String {
        let day = Calendar.current.startOfDay(for: Date())
        let time = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
        return time.formatted(date: .omitted, time: .shortened)
    }

    private var tomorrow: Date {
        let next = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86_400)
        return Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: next) ?? next
    }

    private func pause(until date: Date) { choices.change { $0.paused = date } }

    private func open(_ address: String) {
        if let url = URL(string: address) { UIApplication.shared.open(url) }
    }

    private func kind(_ kind: PushKind, _ icon: String, _ title: LocalizedStringKey) -> some View {
        toggle(icon, title, on: !choices.values.off.contains(kind)) { value in
            choices.change { values in
                if value { _ = values.off.remove(kind) } else { _ = values.off.insert(kind) }
            }
        }
    }

    private func toggle(_ icon: String, _ title: LocalizedStringKey, detail: LocalizedStringKey? = nil, on: Bool,
                        set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { set($0) })) { SettingsRow(icon: icon, title: title, detail: detail) }
            .tint(Color.brand)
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
        ("Trendy", [
            Question(title: "Skąd biorą się trendy?",
                     answer: "Wrzucasz zwykły post. Gdy ktoś go potrenduje, czyli odpowie swoim zdjęciem albo filmem, z obu postów robi się trend. Kolejne odpowiedzi dołączają do niego."),
            Question(title: "Jak trendować?",
                     answer: "Stuknij pomarańczowy przycisk z T i dodaj swoje zdjęcie albo film. Twój post stanie w tym samym trendzie. Między postami trendu przechodzisz przesunięciem w bok albo stuknięciem miniatury na drabince."),
            Question(title: "Kto jest na 1. miejscu?",
                     answer: "Post, który zebrał najwięcej polubień i komentujących osób. Jedna osoba liczy się raz za polubienie i raz za komentowanie, a własne się nie liczą. Nie ma limitu czasu, więc każdy post można przebić."),
            Question(title: "Kto zaczął trend?",
                     answer: "Autor pierwszego posta. Podpis „Start trendu” zostaje przy nim także wtedy, gdy straci prowadzenie."),
            Question(title: "Czy mogę dodać zdjęcie z galerii?",
                     answer: "Tak. Otwórz aparat i stuknij ikonę galerii. Wybierzesz zdjęcie albo film, ustawisz kadr, a z długiego filmu weźmiesz 15 sekund."),
            Question(title: "Jak publikuje się w tle?",
                     answer: "Po stuknięciu „Opublikuj” aparat się zamyka, a wysyłka trwa dalej. Postęp widać obok zakładek feedu i w aktywności na żywo na ekranie blokady.")
        ]),
        ("Znajomi i wiadomości", [
            Question(title: "Jak dodać znajomego?",
                     answer: "Wejdź w Odkrywaj, wyszukaj osobę i stuknij „Zaproś”. Gdy zaakceptuje, jej posty znajdziesz w zakładce Znajomi."),
            Question(title: "Jak oznaczyć znajomego?",
                     answer: "Wpisz @ w opisie, komentarzu albo opisie profilu i wybierz osobę z podpowiedzi. Oznaczenie jest podświetlone, a stuknięcie otwiera profil."),
            Question(title: "Dlaczego nie mogę napisać do tej osoby?",
                     answer: "Osoba mogła ograniczyć wiadomości do znajomych albo je wyłączyć. Wiadomość do osoby spoza znajomych trafia najpierw do jej próśb."),
            Question(title: "Jak zablokować kogoś?",
                     answer: "Wejdź na profil osoby, stuknij „…” i wybierz „Zablokuj”. Zablokowane osoby znajdziesz w Ustawieniach → Prywatność → Zablokowani.")
        ]),
        ("Zgłaszanie i bezpieczeństwo", [
            Question(title: "Jak zgłosić post?",
                     answer: "Stuknij „…” obok posta, wybierz „Zgłoś post” i podaj powód. Zgłoszenie jest anonimowe, a post znika z Twojego feedu."),
            Question(title: "Co się dzieje ze zgłoszeniem?",
                     answer: "Trafia do zespołu, który je sprawdza. Posty łamiące zasady są usuwane.")
        ]),
        ("Konto", [
            Question(title: "Jak zmienić zdjęcie, nazwę albo nick?",
                     answer: "Zdjęcie, nazwę i opis zmienisz na swoim profilu: stuknij ołówek po prawej. Nick zmienisz w Ustawienia → Konto → Nick, raz na 30 dni."),
            Question(title: "Jak zmienić hasło?",
                     answer: "Ustawienia → Bezpieczeństwo → Zmień hasło. Wyślemy link na Twój e-mail."),
            Question(title: "Jak usunąć konto?",
                     answer: "Ustawienia → Konto → Usuń konto. Zdjęcia, filmy, komentarze, znajomi i wiadomości zostaną skasowane. Tego nie można cofnąć."),
            Question(title: "Powiadomienia nie przychodzą.",
                     answer: "Sprawdź Ustawienia → Powiadomienia w Trendy oraz ustawienia iPhone'a: Ustawienia → Trendy → Powiadomienia. Upewnij się też, że tryb skupienia ich nie wycisza.")
        ])
    ]

    var body: some View {
        List {
            ForEach(Array(sections.enumerated()), id: \.offset) { _, group in
                Section(header: Text(group.0).foregroundStyle(Color.textSecondary)) {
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
                    SettingsRow(icon: "envelope.fill", title: "Napisz do wsparcia", value: nil)
                }
            } footer: {
                Text("Nie znalazłeś odpowiedzi? Zespół odpowie na Twój e-mail.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Pomoc")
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
                Section(header: Text("Temat").foregroundStyle(Color.textSecondary)) {
                    TextField("Czego dotyczy sprawa?", text: $subject, prompt: Text("Czego dotyczy sprawa?").foregroundStyle(Color.textHint))
                        .onChange(of: subject) { _, value in if value.count > 100 { subject = String(value.prefix(100)) } }
                }
                .listRowBackground(Color.surface)
                Section {
                    TextField("Opisz problem", text: $message, prompt: Text("Opisz problem").foregroundStyle(Color.textHint), axis: .vertical)
                        .lineLimit(5...12)
                        .onChange(of: message) { _, value in if value.count > 2000 { message = String(value.prefix(2000)) } }
                } header: {
                    Text("Wiadomość").foregroundStyle(Color.textSecondary)
                } footer: {
                    Text("\(message.count)/2000. Odpowiemy e-mailem na adres przypisany do Twojego konta.").foregroundStyle(Color.textSecondary)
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
                            if sending { Spacer(); TrendyLoader() }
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
                    Text(verbatim: "Who’s Trendy?")
                        .font(.subheadline).foregroundStyle(Color.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
            }
            Section {
                SettingsRow(icon: "app.badge", title: "Wersja", value: appVersion)
            }
            .listRowBackground(Color.surface)
            // What the licence of the songs asks for: who made them, the licence, and what was changed.
            Section(header: Text("Muzyka").foregroundStyle(Color.textSecondary)) {
                Text("Utwory na wolnych licencjach Creative Commons. W postach gra 15-sekundowy fragment, z wyrównaną głośnością.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary)
                NavigationLink("Autorzy i licencje") { SongCredits() }
            }
            .listRowBackground(Color.surface)
            Section(header: Text("Zasady społeczności").foregroundStyle(Color.textSecondary)) {
                Text("Szanuj innych: bez nękania, nienawiści i spamu. Publikuj tylko zdjęcia, do których masz prawo. Nie oznaczaj osób, które sobie tego nie życzą. Posty łamiące zasady usuwamy, a konta po powtarzających się naruszeniach blokujemy.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary)
                Link("Regulamin", destination: URL(string: "https://whostrendy.com/terms.html")!)
                Link("Polityka prywatności", destination: URL(string: "https://whostrendy.com/privacy.html")!)
                Link("Formularz kontaktu", destination: URL(string: "https://whostrendy.com/support.html")!)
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
                    PersonText(person: person, name: true).font(.subheadline.weight(.bold))
                    Text(store.nick(person)).font(.footnote).foregroundStyle(Color.textSecondary)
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
        .background(Color.canvas.ignoresSafeArea())
        .centeredTitle("Zablokowani")
        .backTile()
    }
}

/// Everybody whose music comes with the app, with the licence of every song.
struct SongCredits: View {
    private static let licenses = ["CC BY 4.0": "https://creativecommons.org/licenses/by/4.0/",
                                   "CC BY 3.0": "https://creativecommons.org/licenses/by/3.0/",
                                   "CC0": "https://creativecommons.org/publicdomain/zero/1.0/"]

    var body: some View {
        let artists = Dictionary(grouping: SongBook.all, by: \.artist)
        List {
            ForEach(artists.keys.sorted(), id: \.self) { artist in
                Section {
                    ForEach(artists[artist] ?? []) { song in
                        if let page = URL(string: song.link) {
                            Link(destination: page) {
                                HStack {
                                    Text(verbatim: song.title).foregroundStyle(Color.textPrimary)
                                    Spacer(minLength: 8)
                                    Text(verbatim: song.license).font(.caption).foregroundStyle(Color.textSecondary)
                                }
                            }
                        }
                    }
                } header: { Text(verbatim: artist).foregroundStyle(Color.textSecondary) }
            }
            .listRowBackground(Color.surface)
            Section {
                Link(destination: URL(string: "https://music.apple.com")!) { Text(verbatim: "Apple Music") }
                Link(destination: URL(string: "https://lrclib.net")!) { Text(verbatim: "LRCLIB") }
            } header: {
                Text("Muzyka z internetu").foregroundStyle(Color.textSecondary)
            } footer: {
                Text("Fragmenty utworów udostępnia iTunes, a teksty z czasami biblioteka LRCLIB. Utwory i teksty należą do ich autorów. Link do całego utworu znajdziesz w menu posta. Serwisy te widzą adres IP urządzenia i to, czego szukasz.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
            Section {
                Link(destination: URL(string: "https://klipy.com")!) { Text(verbatim: "KLIPY") }
            } header: {
                Text(verbatim: "GIF").foregroundStyle(Color.textSecondary)
            } footer: {
                Text(verbatim: "Powered by KLIPY").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
            Section(header: Text("Licencje").foregroundStyle(Color.textSecondary)) {
                ForEach(Self.licenses.keys.sorted(), id: \.self) { name in
                    if let page = URL(string: Self.licenses[name] ?? "") { Link(destination: page) { Text(verbatim: name) } }
                }
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Autorzy i licencje")
    }
}

/// The guide as a page of the settings.
private struct GuidePage: View {
    var body: some View {
        ScrollView { TrendGuide().padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity) }
            .settingsPage("Tak działa Trendy")
    }
}
