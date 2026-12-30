import AuthenticationServices
import CryptoKit
import FirebaseCore
import SwiftUI

/// Signing in with Google through the system's own sign-in sheet: the page of Google hands back a code, and the code is
/// exchanged for the token that Firebase takes. The app has no secret; the code is bound to this phone by a proof (PKCE).
enum GoogleSignIn {
    /// The public number of the app at Google: in Info.plist, or in the Firebase file once Google is switched on in the
    /// project. Without it there is no button.
    static var client: String? {
        #if DEBUG
        if ScreenTour.screen?.hasPrefix("auth") == true { return "tour" }
        #endif
        let given = Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String
        guard let id = given ?? FirebaseApp.app()?.options.clientID, id.hasSuffix(suffix) else { return nil }
        return id
    }
    private static let suffix = ".apps.googleusercontent.com"

    /// Nil when the person closed the sheet.
    @MainActor static func run(_ web: WebAuthenticationSession) async throws -> (id: String, access: String)? {
        guard let client else { throw CloudFailure(failed) }
        let scheme = "com.googleusercontent.apps." + client.dropLast(suffix.count)
        let back = scheme + ":/oauth2redirect"
        let proof = random(), state = random()
        var page = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
        page?.queryItems = [
            URLQueryItem(name: "client_id", value: client), URLQueryItem(name: "redirect_uri", value: back),
            URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "state", value: state), URLQueryItem(name: "prompt", value: "select_account"),
            URLQueryItem(name: "code_challenge", value: encoded(Data(SHA256.hash(data: Data(proof.utf8))))),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        guard let url = page?.url else { throw CloudFailure(failed) }
        let answer: URL
        do { answer = try await web.authenticate(using: url, callbackURLScheme: scheme) } catch {
            if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return nil }
            throw CloudFailure(failed)
        }
        let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if value("error") == "access_denied" { return nil }
        guard value("state") == state, let code = value("code"),
              let exchange = URL(string: "https://oauth2.googleapis.com/token") else { throw CloudFailure(failed) }
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "client_id", value: client), URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "code_verifier", value: proof), URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "redirect_uri", value: back),
        ]
        var request = URLRequest(url: exchange, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // A plus would be read as a space.
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let tokens = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = tokens["id_token"] as? String, let access = tokens["access_token"] as? String else { throw CloudFailure(failed) }
        return (id, access)
    }

    private static var failed: String { String(localized: "Nie udało się zalogować przez Google. Spróbuj ponownie.") }

    private static func random() -> String {
        // The system's generator is made for secrets.
        encoded(Data((0..<32).map { _ in UInt8.random(in: 0...255) }))
    }

    private static func encoded(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
