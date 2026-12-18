import FirebaseAuth
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var store: SocialStore
    @ObservedObject private var push = PushCenter.shared
    @State private var signingOut = false
    @State private var message: String?
    @State private var sendingReset = false
    @State private var savingInvites = false
    @State private var deleting = false
    @State private var deletingNow = false

    private var email: String { Auth.auth().currentUser?.email ?? "" }
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            Section("Konto") {
                NavigationLink {
                    let me = store.viewer
                    ProfileEditor(name: store.name(me), handle: String(store.handle(me).dropFirst()),
                                  bio: store.bio(me), avatarPostID: store.avatarPostID(me))
                } label: {
                    row("person.crop.circle", "Edytuj profil i zdjęcie",
                        detail: "Zdjęcie profilowe wybierasz ze swoich postów.")
                }
                row("textformat", "Nazwa", detail: nameDetail, value: store.name(store.viewer))
                row("at", "Uchwyt", value: store.handle(store.viewer))
                if !email.isEmpty { row("envelope", "E-mail", value: email) }
                Button {
                    Task { await resetPassword() }
                } label: {
                    HStack {
                        row("key", "Zmień hasło", detail: "Wyślemy link na Twój e-mail.")
                        if sendingReset { ProgressView() }
                    }
                }
                .disabled(email.isEmpty || sendingReset)
            }
            .listRowBackground(Color.surface)
            Section {
                Picker(selection: Binding(
                    get: { everyone }, set: { setInvites($0) }
                )) {
                    Text("Wszyscy").tag(true)
                    Text("Nikt").tag(false)
                } label: {
                    row("person.badge.plus", "Kto może Cię zapraszać")
                }
                .disabled(savingInvites)
                Picker(selection: Binding(
                    get: { store.messagesPolicy }, set: { setMessages($0) }
                )) {
                    Text("Wszyscy").tag("everyone")
                    Text("Znajomi").tag("friends")
                    Text("Nikt").tag("nobody")
                } label: {
                    row("bubble.left", "Kto może do Ciebie pisać",
                        detail: "Wiadomości od osób spoza znajomych trafiają do próśb.")
                }
                .disabled(savingInvites)
                NavigationLink {
                    BlockedView()
                } label: {
                    row("nosign", "Zablokowani", value: store.blockedPeople.isEmpty ? nil : "\(store.blockedPeople.count)")
                }
                row("photo", "Zdjęcie główne", detail: "Widzą je wszyscy.")
                row("person.2", "Klatki RAULS", detail: "Tylko znajomi, po obustronnej akceptacji zaproszenia.")
                row("person.fill.xmark", "Usunięcie znajomego", detail: "Od razu odbiera mu dostęp do klatek.")
            } header: {
                Text("Prywatność")
            } footer: {
                Text("Zestawu klatek RAULS nie można wyłączyć ani usunąć po zrobieniu zdjęcia.")
            }
            .listRowBackground(Color.surface)
            Section {
                if push.allowed {
                    row("bell.badge", "Powiadomienia", value: "Włączone")
                } else if push.status == .denied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        row("bell.slash", "Powiadomienia", detail: "Wyłączone w ustawieniach iPhone'a. Stuknij, aby je otworzyć.")
                    }
                } else {
                    Button { Task { await push.enable() } } label: {
                        row("bell", "Włącz powiadomienia", detail: "Wiadomości, zaproszenia, komentarze i polubienia.")
                    }
                }
            } header: {
                Text("Powiadomienia")
            }
            .listRowBackground(Color.surface)
            Section("O aplikacji") {
                row("info.circle", "Wersja", value: version)
            }
            .listRowBackground(Color.surface)
            Section {
                Button("Wyloguj się", role: .destructive) { signingOut = true }
                Button("Usuń konto", role: .destructive) { deleting = true }
                    .disabled(deletingNow)
            } footer: {
                Text("Usunięcie konta kasuje Twoje zdjęcia z klatkami RAULS, komentarze, znajomych i wiadomości. Tego nie można cofnąć.")
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .background(NightBackdrop())
        .navigationTitle("Ustawienia")
        .task { await push.refresh() }
        .navigationBarTitleDisplayMode(.inline)
        .tint(Color.brand)
        .confirmationDialog("Wylogować się z konta?", isPresented: $signingOut, titleVisibility: .visible) {
            Button("Wyloguj się", role: .destructive) {
                Task {
                    do { try await session.signOut() } catch { message = error.localizedDescription }
                }
            }
            Button("Anuluj", role: .cancel) {}
        }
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
            Text("Zdjęcia, klatki RAULS, komentarze, znajomi i wiadomości zostaną skasowane.")
        }
        .alert("Ustawienia", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private var everyone: Bool { store.acceptsInvites(store.viewer) }

    private var nameDetail: String? {
        if let unlock = store.nameUnlocks {
            return "Zmiana możliwa od \(unlock.formatted(date: .long, time: .omitted))."
        }
        return "Nazwę możesz zmienić raz na 30 dni."
    }

    private func row(_ icon: String, _ title: String, detail: String? = nil, value: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let value {
                Spacer(minLength: 8)
                Text(value).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func setMessages(_ policy: String) {
        savingInvites = true
        Task {
            defer { savingInvites = false }
            do { try await store.setMessages(policy) }
            catch { message = error.localizedDescription }
        }
    }

    private func setInvites(_ value: Bool) {
        savingInvites = true
        Task {
            defer { savingInvites = false }
            do { try await store.setInvites(everyone: value) }
            catch { message = error.localizedDescription }
        }
    }

    private func resetPassword() async {
        sendingReset = true
        defer { sendingReset = false }
        do {
            try await session.reset(email: email)
            message = "Wysłaliśmy link do zmiany hasła na \(email)."
        } catch {
            message = error.localizedDescription
        }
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
                    Text(store.handle(person)).font(.footnote).foregroundStyle(.secondary)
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
        .navigationTitle("Zablokowani")
        .navigationBarTitleDisplayMode(.inline)
    }
}
