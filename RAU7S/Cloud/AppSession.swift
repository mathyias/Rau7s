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
        case 17007: return String(localized: "Ten adres ma już konto. Zaloguj się lub odzyskaj hasło.")
        case 17008: return String(localized: "Podaj prawidłowy adres e-mail.")
        case 17004, 17009, 17011: return String(localized: "Niepoprawny e-mail lub hasło.")
        case 17026: return String(localized: "Ustaw silniejsze hasło zgodne z wymaganiami projektu.")
        case 17005: return String(localized: "To konto zostało wyłączone.")
        case 17010: return String(localized: "Za dużo prób. Odczekaj chwilę i spróbuj ponownie.")
        case 17006: return String(localized: "Logowanie e-mailem nie jest włączone w Firebase.")
        case 17020, 14, -1009, -13030: return String(localized: "Nie udało się połączyć. Sprawdź dostęp do internetu.")
        case 7, -13021: return String(localized: "Brak uprawnień. Sprawdź dostęp do danych i reguły Firebase.")
        default: return String(localized: "Nie udało się ukończyć operacji. Spróbuj ponownie. (\(value.code))")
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

    /// Sign in with Apple: the Apple identity token is exchanged for a Firebase credential. A first-time person
    /// has no profile document yet, so the normal "complete your profile" step follows.
    func signInWithApple(idToken: String, rawNonce: String, fullName: PersonNameComponents?) async throws {
        do {
            let credential = OAuthProvider.appleCredential(withIDToken: idToken, rawNonce: rawNonce, fullName: fullName)
            let result = try await Auth.auth().signIn(with: credential)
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

    /// Asks the deleteAccount Cloud Function to remove the account and all of its data, then signs out locally.
    func deleteAccount() async throws {
        guard configured, let user = Auth.auth().currentUser, let project = FirebaseApp.app()?.options.projectID,
              let url = URL(string: "https://europe-west1-\(project).cloudfunctions.net/deleteAccount") else {
            throw CloudFailure(String(localized: "Nie można usunąć konta. Spróbuj ponownie później."))
        }
        do {
            let token = try await user.getIDToken()
            var request = URLRequest(url: url, timeoutInterval: 120)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.httpBody = Data(#"{"data":{}}"#.utf8)
            let (_, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw CloudFailure(String(localized: "Usuwanie konta jest chwilowo niedostępne. Spróbuj ponownie później."))
            }
        } catch let failure as CloudFailure {
            throw failure
        } catch {
            throw CloudFailure(CloudFailure.describe(error))
        }
        await cover()
        try? Auth.auth().signOut()
        closeCloud()
    }

    private func closeCloud() {
        restoring = false
        restoreError = nil
        store?.close()
        store = nil
        needsProfile = false
        MediaLoader.clearDisk()
    }

    /// The name closes over the app (ClosingMark) before anything under it changes.
    @Published var leaving = false

    private func cover() async {
        withAnimation(.easeOut(duration: 0.28)) { leaving = true }
        try? await Task.sleep(for: .milliseconds(320))
    }

    /// Nobody is signed in any more, so the page under the mark is the one to sign in on.
    var left: Bool { store == nil && !needsProfile && !restoring }

    func signOut() async throws {
        await cover()
        if configured {
            await PushCenter.shared.forget()
            do { try Auth.auth().signOut() } catch {
                withAnimation(.easeOut(duration: 0.28)) { leaving = false }
                throw error
            }
        }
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
                    TextField("Nick", text: $handle)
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
                    Task {
                        do { try await session.signOut() } catch { session.problem = CloudFailure.describe(error) }
                    }
                }
            }
            .centeredTitle("Twój profil")
            .onAppear {
                // Sign in with Apple hands over the name only the first time.
                if name.isEmpty, let known = Auth.auth().currentUser?.displayName { name = known }
            }
            .disabled(busy)
            .overlay { if busy { RaulsLoader(size: 46, glass: true) } }
        }
    }
}
