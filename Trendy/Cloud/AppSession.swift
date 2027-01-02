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
        case 17012: return String(localized: "Ten e-mail ma już konto. Zaloguj się tak jak wcześniej.")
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

    private func open(_ uid: String, byHand: Bool = false) async throws {
        let doc = try await Firestore.firestore().collection("users").document(uid).getDocument(source: .server)
        guard Auth.auth().currentUser?.uid == uid else { return }
        if doc.exists {
            if byHand { enter() }
            start(uid)
        } else { needsProfile = true }
    }

    private func start(_ uid: String) {
        guard Auth.auth().currentUser?.uid == uid else { return }
        needsProfile = false
        store = SocialStore(cloud: FirebaseLibrary(uid: uid))
        #if DEBUG
        if ScreenTour.screen != nil { return }
        #endif
        Task { await AccountServer.opened() }
    }

    func signIn(email: String, password: String) async throws {
        do {
            let result = try await Auth.auth().signIn(withEmail: email, password: password)
            try await open(result.user.uid, byHand: true)
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    /// Sign in with Apple: the Apple identity token is exchanged for a Firebase credential. A first-time person
    /// has no profile document yet, so the normal "complete your profile" step follows.
    func signInWithApple(idToken: String, rawNonce: String, fullName: PersonNameComponents?) async throws {
        do {
            let credential = OAuthProvider.appleCredential(withIDToken: idToken, rawNonce: rawNonce, fullName: fullName)
            let result = try await Auth.auth().signIn(with: credential)
            try await open(result.user.uid, byHand: true)
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    /// The server has checked the passkey and gives a token for the account it belongs to.
    func signInWithPasskey(token: String) async throws {
        do {
            let result = try await Auth.auth().signIn(withCustomToken: token)
            try await open(result.user.uid, byHand: true)
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    /// Sends a link to the new address; the old one works until it is opened.
    func change(email: String, password: String) async throws {
        guard let user = Auth.auth().currentUser, let old = user.email else { throw LibraryError.forbidden }
        do {
            try await user.reauthenticate(with: EmailAuthProvider.credential(withEmail: old, password: password))
            _ = try await user.getIDToken(forcingRefresh: true)
            if try await AccountServer.change(email: email) { return }
            try await user.sendEmailVerification(beforeUpdatingEmail: email)
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    /// Whether the person has a password here at all, or comes with Apple or Google.
    static var hasPassword: Bool { Auth.auth().currentUser?.providerData.contains { $0.providerID == "password" } == true }

    /// Google's token becomes a Firebase credential, as Apple's does.
    func signInWithGoogle(idToken: String, accessToken: String) async throws {
        do {
            let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: accessToken)
            let result = try await Auth.auth().signIn(with: credential)
            try await open(result.user.uid, byHand: true)
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    /// Only the account; who the person is they say in SetupView, whichever way they came.
    func register(email: String, password: String) async throws {
        do {
            _ = try await Auth.auth().createUser(withEmail: email, password: password)
            needsProfile = true
        } catch { throw CloudFailure(CloudFailure.describe(error)) }
    }

    func saveNewProfile(name: String, handle: String, bio: String, picture: Data?) async throws {
        guard let uid = Auth.auth().currentUser?.uid else { throw LibraryError.forbidden }
        try await FirebaseLibrary.saveProfile(uid: uid, name: name, handle: handle, bio: bio, avatarPostID: nil,
                                              avatarUpload: picture, previous: nil)
    }

    private func enter() {
        #if DEBUG
        if ScreenTour.screen != nil { return }
        #endif
        withAnimation(.easeOut(duration: 0.25)) { entering = true }
    }

    func finishSetup() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        enter()
        start(uid)
    }

    func reset(email: String) async throws {
        do {
            if try await AccountServer.reset(email: email) { return }
            try await Auth.auth().sendPasswordReset(withEmail: email)
        } catch {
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
        UserDefaults.standard.removeObject(forKey: "taste-" + user.uid)
        DayClock.shared.run(nil)
        UserDefaults.standard.removeObject(forKey: DayClock.key(user.uid))
        Drafts.shared.wipe(user.uid)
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
    /// The name opens out of the T (OpeningMark) while the app is made ready under it.
    @Published var entering = false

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
