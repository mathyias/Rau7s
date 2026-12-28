import SwiftUI
import AuthenticationServices
import FirebaseCore
import FirebaseAuth
import LocalAuthentication

/// What this phone knows its owner by: some have Face ID, some Touch ID.
enum Biometry {
    private static let kind: LABiometryType = {
        let context = LAContext()
        // The kind is known only after asking, whatever the answer is. Nothing is shown to the person.
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType
    }()

    /// Apple's name for it, the same in every language, or nil on a phone without either.
    static var name: String? {
        switch kind {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        default: nil
        }
    }

    static var symbol: String {
        switch kind {
        case .faceID: "faceid"
        case .touchID: "touchid"
        default: "key.fill"
        }
    }
}

/// Signing in with Face ID or Touch ID instead of a password. The phone keeps the key, the server (functions/passkeys.js) only the public half.
@MainActor
enum Passkeys {
    struct Key: Decodable, Identifiable, Equatable {
        let id: String, name: String
        /// Milliseconds since 1970, as the server says them.
        let created: Double
        let used: Double?
        var added: Date { Date(timeIntervalSince1970: created / 1000) }
        var last: Date? { used.map { Date(timeIntervalSince1970: $0 / 1000) } }
    }

    private struct Answer<Value: Decodable>: Decodable { let result: Value }
    private struct Question: Decodable {
        struct Options: Decodable {
            struct User: Decodable { let id: String, name: String }
            struct Other: Decodable { let id: String }
            let challenge: String
            let user: User?
            let excludeCredentials: [Other]?
        }
        let id: String
        let options: Options
    }
    private struct Ticket: Decodable { let token: String }
    private struct Keys: Decodable { let items: [Key] }
    private struct Done: Decodable {}

    private static let party = "whostrendy.com"
    private static var trouble: CloudFailure { CloudFailure(String(localized: "Klucz dostępu nie zadziałał. Spróbuj ponownie.")) }

    /// The token to sign in with, or nil when the person changed their mind.
    static func signIn(with controller: AuthorizationController) async throws -> String? {
        let asked: Question = try await call("loginOptions")
        guard let challenge = bytes(asked.options.challenge) else { throw trouble }
        let request = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: party)
            .createCredentialAssertionRequest(challenge: challenge)
        request.userVerificationPreference = .required
        guard let result = try await perform(request, with: controller) else { return nil }
        guard case .passkeyAssertion(let key) = result else { throw trouble }
        let ticket: Ticket = try await call("login", ["id": asked.id, "response": response(key.credentialID, [
            "clientDataJSON": text(key.rawClientDataJSON), "authenticatorData": text(key.rawAuthenticatorData),
            "signature": text(key.signature), "userHandle": text(key.userID)])])
        return ticket.token
    }

    /// Makes a key for whoever is signed in. False when they changed their mind.
    static func add(with controller: AuthorizationController) async throws -> Bool {
        let asked: Question = try await call("registerOptions")
        guard let challenge = bytes(asked.options.challenge), let user = asked.options.user, let id = bytes(user.id) else { throw trouble }
        let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: party)
        let request = provider.createCredentialRegistrationRequest(challenge: challenge, name: user.name, userID: id)
        request.userVerificationPreference = .required
        if #available(iOS 17.4, *) {
            request.excludedCredentials = (asked.options.excludeCredentials ?? []).compactMap { bytes($0.id) }
                .map { ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0) }
        }
        guard let result = try await perform(request, with: controller) else { return false }
        guard case .passkeyRegistration(let key) = result, let attestation = key.rawAttestationObject else { throw trouble }
        let ticket: Ticket = try await call("register", ["id": asked.id, "name": UIDevice.current.model, "response": response(key.credentialID, [
            "clientDataJSON": text(key.rawClientDataJSON), "attestationObject": text(attestation)])])
        // From now on this phone is known to have been opened with a key.
        try await renew(ticket.token)
        return true
    }

    static func list() async throws -> [Key] {
        let keys: Keys = try await call("list")
        return keys.items
    }

    static func remove(_ key: Key) async throws { let _: Done = try await call("remove", ["key": key.id]) }

    /// Every other phone and browser is signed out; this one goes on with a token of its own.
    static func signOutOthers() async throws {
        let ticket: Ticket = try await call("signOutOthers", ["keep": PushCenter.shared.token ?? ""])
        try await renew(ticket.token)
        try? await AccountServer.forgetOthers()
    }

    private static func renew(_ token: String) async throws { _ = try await Auth.auth().signIn(withCustomToken: token) }

    private static func perform(_ request: ASAuthorizationRequest, with controller: AuthorizationController) async throws -> ASAuthorizationResult? {
        do { return try await controller.performRequest(request) }
        catch {
            if (error as? ASAuthorizationError)?.code == .canceled { return nil }
            if #available(iOS 18.0, *), (error as? ASAuthorizationError)?.code == .matchedExcludedCredential {
                throw CloudFailure(String(localized: "Ten iPhone ma już klucz dostępu do tego konta."))
            }
            throw trouble
        }
    }

    private static func response(_ id: Data, _ parts: [String: String]) -> [String: Any] {
        ["id": text(id), "rawId": text(id), "type": "public-key", "clientExtensionResults": [String: String](), "response": parts]
    }

    private static func call<Value: Decodable>(_ action: String, _ more: [String: Any] = [:]) async throws -> Value {
        guard let project = FirebaseApp.app()?.options.projectID,
              let url = URL(string: "https://europe-west1-\(project).cloudfunctions.net/passkey") else { throw trouble }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let user = Auth.auth().currentUser {
            request.setValue("Bearer \(try await user.getIDToken())", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["data": more.merging(["action": action]) { $1 }])
        let data: Data, answer: URLResponse
        do { (data, answer) = try await URLSession.shared.data(for: request) } catch { throw CloudFailure(CloudFailure.describe(error)) }
        switch (answer as? HTTPURLResponse)?.statusCode {
        case 200: return try JSONDecoder().decode(Answer<Value>.self, from: data).result
        case 404 where action == "login":
            throw CloudFailure(String(localized: "Ten klucz dostępu nie pasuje do żadnego konta."))
        case 403 where action == "registerOptions" || action == "remove":
            throw CloudFailure(String(localized: "Wyloguj się i zaloguj kluczem dostępu, a potem spróbuj ponownie."))
        default: throw trouble
        }
    }

    private static func text(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func bytes(_ text: String) -> Data? {
        let plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }
}
