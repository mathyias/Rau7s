import SwiftUI
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

struct CloudFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }

    static func describe(_ error: Error) -> String {
        if let message = (error as? CloudFailure)?.message { return message }
        if let local = error as? LibraryError { return local.localizedDescription }
        let value = error as NSError
        switch value.code {
        case 17007: return "Ten adres ma już konto. Zaloguj się lub odzyskaj hasło."
        case 17008: return "Podaj prawidłowy adres e-mail."
        case 17004, 17009, 17011: return "Niepoprawny e-mail lub hasło."
        case 17026: return "Ustaw silniejsze hasło zgodne z wymaganiami projektu."
        case 17005: return "To konto zostało wyłączone."
        case 17010: return "Za dużo prób. Odczekaj chwilę i spróbuj ponownie."
        case 17006: return "Logowanie e-mailem nie jest włączone w Firebase."
        case 17020, 14, -1009, -13030: return "Nie udało się połączyć. Sprawdź dostęp do internetu."
        case 7, -13021: return "Brak uprawnień. Sprawdź dostęp do danych i reguły Firebase."
        default: return "Nie udało się ukończyć operacji. Spróbuj ponownie. (\(value.code))"
        }
    }
}

@MainActor
final class AppSession: ObservableObject {
    @Published private(set) var store: SocialStore?
    @Published private(set) var restoring = false
    @Published private(set) var restoreError: String?
    @Published private(set) var needsProfile = false
    @Published var problem: String?
    let configured: Bool

    init() {
        #if DEBUG
        // UI tests only: CI has no Firebase project. This code is not compiled into Release builds.
        if CommandLine.arguments.contains("--uitest-fixture") {
            configured = false
            store = SocialStore()
            return
        }
        #endif
        guard let url = Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist"),
              let options = FirebaseOptions(contentsOfFile: url.path),
              options.bundleID == Bundle.main.bundleIdentifier,
              options.projectID?.isEmpty == false, options.storageBucket?.isEmpty == false else {
            configured = false
            return
        }
        configured = true
        FirebaseApp.configure()
        let db = Firestore.firestore()
        let settings = db.settings
        settings.cacheSettings = MemoryCacheSettings()
        db.settings = settings
        restoring = true
        // Wait for Auth to finish keychain hydration. Subsequent sign-ins are
        // handled by signIn/register after their profile writes have finished.
        _ = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let uid = user?.uid
            Task { @MainActor in
                guard let self, Auth.auth().currentUser?.uid == uid else { return }
                if uid == nil { self.closeCloud() }
                else if self.restoring { await self.restore() }
            }
        }
    }

    func restore() async {
        guard let uid = Auth.auth().currentUser?.uid else { closeCloud(); return }
        restoring = true
        restoreError = nil
        defer { restoring = false }
        do { try await open(uid) }
        catch {
            if Auth.auth().currentUser?.uid == uid { restoreError = CloudFailure.describe(error) }
        }
    }

    private func open(_ uid: String) async throws {
        let doc = try await Firestore.firestore().collection("users").document(uid).getDocument(source: .server)
        guard Auth.auth().currentUser?.uid == uid else { return }
        if doc.exists { start(uid) } else { needsProfile = true }
    }

    private func start(_ uid: String) {
        guard Auth.auth().currentUser?.uid == uid else { return }
        needsProfile = false
        store = SocialStore(cloud: FirebaseLibrary(uid: uid))
    }

    func signIn(email: String, password: String) async throws {
        do {
            let result = try await Auth.auth().signIn(withEmail: email, password: password)
            try await open(result.user.uid)
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func register(name: String, handle: String, email: String, password: String) async throws {
        do {
            let account = try await Auth.auth().createUser(withEmail: email, password: password)
            do {
                try await FirebaseLibrary.saveProfile(uid: account.user.uid, name: name, handle: handle,
                                                      bio: "", avatarPostID: nil, previous: nil)
                start(account.user.uid)
            } catch {
                // Authentication succeeded. Complete the profile without creating another account.
                needsProfile = true
                problem = CloudFailure.describe(error)
            }
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func complete(name: String, handle: String) async throws {
        guard let uid = Auth.auth().currentUser?.uid else { throw LibraryError.forbidden }
        try await FirebaseLibrary.saveProfile(uid: uid, name: name, handle: handle,
                                              bio: "", avatarPostID: nil, previous: nil)
        start(uid)
    }

    func reset(email: String) async throws {
        do { try await Auth.auth().sendPasswordReset(withEmail: email) }
        catch {
            if (error as NSError).code == 17011 { return }
            throw CloudFailure(CloudFailure.describe(error))
        }
    }

    private func closeCloud() {
        restoring = false
        restoreError = nil
        store?.close()
        store = nil
        needsProfile = false
    }

    func signOut() throws {
        if configured { try Auth.auth().signOut() }
        closeCloud()
    }
}

struct CompleteProfileView: View {
    @EnvironmentObject private var session: AppSession
    @State private var name = ""
    @State private var handle = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Konto jest utworzone. Uzupełnij profil, aby kontynuować.") {
                    TextField("Imię i nazwisko", text: $name)
                    TextField("Nazwa użytkownika", text: $handle)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                }
                Button("Zapisz profil") {
                    busy = true
                    Task {
                        defer { busy = false }
                        do { try await session.complete(name: name, handle: handle) }
                        catch { session.problem = CloudFailure.describe(error) }
                    }
                }
                Button("Wyloguj się", role: .destructive) {
                    do { try session.signOut() } catch { session.problem = CloudFailure.describe(error) }
                }
            }
            .navigationTitle("Twój profil")
            .disabled(busy)
            .overlay { if busy { ProgressView() } }
        }
    }
}
