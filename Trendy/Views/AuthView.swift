import SwiftUI
import AuthenticationServices
import CryptoKit

/// A page before the app itself: its words at the leading edge, large as the words over the feed, and what is pressed at the
/// bottom, under the thumb. Unfolded, the words stand on the left and everything to fill in on the right.
struct AccountPage<Head: View, Fields: View, Actions: View>: View {
    @ViewBuilder let head: Head
    @ViewBuilder let fields: Fields
    @ViewBuilder let actions: Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= 600, !typeSize.isAccessibilitySize {
                HStack(spacing: 0) {
                    head.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    Rectangle().fill(Color.hairline).frame(width: 1).ignoresSafeArea()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 28) {
                            fields
                            Spacer(minLength: 0)
                            VStack(spacing: 10) { actions }
                        }
                        .padding(28)
                        .frame(maxWidth: 480, minHeight: proxy.size.height, alignment: .topLeading)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.interactively)
                    .frame(width: proxy.size.width * 0.54)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        head
                        fields
                    }
                    .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 16)
                    .frame(maxWidth: 520, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 10) { actions }
                        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 14)
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity)
                        .background(Color.canvas)
                }
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .tint(Color.brand)
    }
}

/// The words of such a page.
struct AccountTitle: View {
    let title: LocalizedStringKey
    var text: LocalizedStringKey?

    init(_ title: LocalizedStringKey, _ text: LocalizedStringKey? = nil) {
        self.title = title
        self.text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.heading(22)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if let text { Text(text).font(.body).foregroundStyle(Color.textSecondary).fixedSize(horizontal: false, vertical: true) }
        }
        .foregroundStyle(Color.textPrimary)
    }
}

/// The large button at the bottom of such a page.
struct AccountButton: View {
    enum Look { case brand, quiet, bare }
    let title: LocalizedStringKey
    var look = Look.brand
    var working = false
    var picture: Image?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if working { TrendyLoader(size: 24, ink: look == .brand ? .white : .textPrimary) }
                else if let picture { picture.resizable().scaledToFit().frame(width: 19, height: 19) }
                Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: look == .bare ? 44 : 54)
            .foregroundStyle(look == .brand ? Color.white : Color.textPrimary)
            .background(look == .brand ? Color.brand : look == .quiet ? Color.surface : .clear, in: Tile())
            .overlay { if look == .quiet { Tile().strokeBorder(Color.hairline) } }
            .contentShape(Tile())
        }
        .buttonStyle(AccountPress())
    }
}

private struct AccountPress: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(enabled ? configuration.isPressed ? 0.75 : 1 : 0.42)
    }
}

/// A line to write on, as in the profile editor: no box, a small caption over it and a rule under it.
struct AccountField<Content: View>: View {
    let title: LocalizedStringKey
    var active = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(active ? Color.textPrimary : Color.textSecondary)
            content.font(.body).textFieldStyle(.plain).frame(minHeight: 44)
            Rectangle().fill(active ? Color.brand : Color.hairline).frame(height: active ? 2 : 1).frame(height: 2)
        }
        .animation(.easeOut(duration: 0.15), value: active)
    }
}

struct AuthView: View {
    private enum Mode { case welcome, signIn, register, reset }
    private enum Field: Hashable { case email, password }

    @EnvironmentObject private var session: AppSession
    @Environment(\.colorScheme) private var scheme
    @Environment(\.webAuthenticationSession) private var web
    @Environment(\.authorizationController) private var authorization
    @FocusState private var focus: Field?
    @State private var mode = Mode.welcome
    @State private var email = ""
    @State private var password = ""
    @State private var visible = false
    /// Said under the lines, where the eye already is.
    @State private var wrong: String?
    @State private var problem: String?
    @State private var working = false
    @State private var google = false
    @State private var unlocking = false
    @State private var resetSent = false
    @State private var nonce = ""

    var body: some View {
        NavigationStack {
            Group {
                if mode == .welcome { welcome } else { form }
            }
            .id(mode)
            .transition(.asymmetric(insertion: .move(edge: mode == .welcome ? .leading : .trailing).combined(with: .opacity), removal: .opacity))
            .toolbarBackground(.hidden, for: .navigationBar)
            .rail {
                if mode != .welcome {
                    Button { go(mode == .reset ? .signIn : .welcome) } label: { Image(systemName: "chevron.left") }
                        .disabled(working)
                        .accessibilityLabel("Wstecz")
                }
            }
        }
        .measuresRail()
        .notice("Nie udało się dokończyć", $problem)
        .choice("Sprawdź pocztę",
                message: "Jeśli istnieje konto z tym adresem, otrzymasz wiadomość z linkiem do ustawienia nowego hasła.",
                isPresented: $resetSent, close: "Wróć do logowania", closed: { go(.signIn) }) {}
        #if DEBUG
        .onAppear { if ScreenTour.screen == "auth-email" { mode = .register } else if ScreenTour.screen == "auth-sign" { mode = .signIn } }
        #endif
    }

    // MARK: The first page

    private var welcome: some View {
        AccountPage {
            VStack(alignment: .leading, spacing: 18) {
                Wordmark().frame(width: 168, height: 42).foregroundStyle(Color.textPrimary)
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: "Who’s Trendy?").font(.heading(28)).minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                    Text("Wrzuć zdjęcie albo film. Ktoś odpowie swoim. Najlepszy prowadzi.")
                        .font(.body).foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                TrendSteps()
            }
            .foregroundStyle(Color.textPrimary)
        } fields: {
            if !session.configured {
                Text("Zainstaluj aktualne wydanie z TestFlight.").foregroundStyle(Color.textSecondary)
            }
        } actions: {
            if session.configured {
                apple
                if GoogleSignIn.client != nil {
                    AccountButton(title: "Kontynuuj z Google", look: .quiet, working: google, picture: Image("GoogleG"), action: withGoogle)
                }
                AccountButton(title: "Załóż konto e-mailem", look: .quiet, picture: Image(systemName: "envelope")) { go(.register) }
                AccountButton(title: "Mam już konto", look: .bare) { go(.signIn) }
                Text("Zakładając konto, akceptujesz [regulamin](https://whostrendy.com/terms.html) i [politykę prywatności](https://whostrendy.com/privacy.html).")
                    .font(.caption).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
                Link("Napisz do nas", destination: URL(string: "https://whostrendy.com/support.html")!)
                    .font(.caption.weight(.semibold)).foregroundStyle(Color.textPrimary).frame(minHeight: 32)
            }
        }
        .disabled(working || google)
    }

    private var apple: some View {
        SignInWithAppleButton(.continue) { request in
            nonce = Self.makeNonce()
            request.requestedScopes = [.fullName, .email]
            request.nonce = Self.sha256(nonce)
        } onCompletion: { result in
            switch result {
            case .success(let authorization):
                guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                      let data = credential.identityToken, let token = String(data: data, encoding: .utf8) else {
                    problem = String(localized: "Apple nie zwróciło danych logowania.")
                    return
                }
                let raw = nonce
                working = true
                Task {
                    defer { working = false }
                    do { try await session.signInWithApple(idToken: token, rawNonce: raw, fullName: credential.fullName) }
                    catch { problem = error.localizedDescription }
                }
            case .failure(let error):
                if (error as? ASAuthorizationError)?.code != .canceled { problem = error.localizedDescription }
            }
        }
        .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
        .id(scheme)
        .frame(height: 54)
        .clipShape(Tile())
    }

    private func withGoogle() {
        google = true
        Task {
            defer { google = false }
            do {
                guard let tokens = try await GoogleSignIn.run(web) else { return }
                try await session.signInWithGoogle(idToken: tokens.id, accessToken: tokens.access)
            } catch { problem = CloudFailure.describe(error) }
        }
    }

    private func withPasskey() {
        guard session.configured, !working else { return }
        focus = nil
        wrong = nil
        working = true
        unlocking = true
        Task {
            defer { working = false; unlocking = false }
            do {
                guard let token = try await Passkeys.signIn(with: authorization) else { return }
                try await session.signInWithPasskey(token: token)
            } catch { wrong = error.localizedDescription }
        }
    }

    private static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = (0..<32).map { _ in UInt8.random(in: 0...255) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: E-mail

    private var form: some View {
        AccountPage {
            switch mode {
            case .register: AccountTitle("Załóż konto", "Podaj e-mail i wymyśl hasło. Nick i zdjęcie ustawisz za chwilę.")
            case .reset: AccountTitle("Nowe hasło", "Wyślemy na Twój e-mail link do ustawienia nowego hasła.")
            default: AccountTitle("Witaj z powrotem", "Zaloguj się e-mailem i hasłem.")
            }
        } fields: {
            VStack(alignment: .leading, spacing: 20) {
                AccountField(title: "E-mail", active: focus == .email) {
                    TextField("ty@example.com", text: $email, prompt: Text("ty@example.com").foregroundStyle(Color.textHint))
                        .textContentType(mode == .signIn ? .username : .emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(mode == .reset ? .send : .next)
                        .onSubmit { if mode == .reset { submit() } else { focus = .password } }
                }
                if mode != .reset {
                    AccountField(title: "Hasło", active: focus == .password) {
                        HStack {
                            Group {
                                if visible { TextField("Co najmniej 6 znaków", text: $password, prompt: Text("Co najmniej 6 znaków").foregroundStyle(Color.textHint)) }
                                else { SecureField("Co najmniej 6 znaków", text: $password, prompt: Text("Co najmniej 6 znaków").foregroundStyle(Color.textHint)) }
                            }
                            .textContentType(mode == .register ? .newPassword : .password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .password)
                            .submitLabel(.go)
                            .onSubmit(submit)
                            Button { visible.toggle(); focus = .password } label: {
                                Image(systemName: visible ? "eye.slash" : "eye").font(.body)
                                    .foregroundStyle(Color.textSecondary).frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(visible ? LocalizedStringKey("Ukryj hasło") : LocalizedStringKey("Pokaż hasło"))
                        }
                    }
                }
                if let wrong {
                    Label { Text(verbatim: wrong) } icon: { Image(systemName: "exclamationmark.circle.fill") }
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
                if mode == .signIn {
                    Button("Nie pamiętam hasła") { go(.reset) }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44).buttonStyle(.plain)
                }
            }
            .disabled(working)
        } actions: {
            Group {
                switch mode {
                case .register:
                    AccountButton(title: "Dalej", working: working, action: submit)
                    AccountButton(title: "Mam już konto", look: .bare) { go(.signIn) }
                case .reset:
                    AccountButton(title: "Wyślij link", working: working, action: submit)
                default:
                    AccountButton(title: "Zaloguj się", working: working && !unlocking, action: submit)
                    AccountButton(title: "Użyj klucza dostępu", look: .quiet, working: unlocking, picture: Image(systemName: Biometry.symbol), action: withPasskey)
                    AccountButton(title: "Załóż konto", look: .bare) { go(.register) }
                }
            }
            .disabled(working)
        }
        .onChange(of: email + password) { wrong = nil }
    }

    private func go(_ target: Mode) {
        focus = nil
        password = ""
        visible = false
        wrong = nil
        withAnimation(.smooth(duration: 0.32)) { mode = target }
    }

    private func submit() {
        guard session.configured, !working else { return }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts.contains(where: \.isEmpty), !address.contains(where: \.isWhitespace) else {
            wrong = String(localized: "Podaj prawidłowy adres e-mail.")
            focus = .email
            return
        }
        guard mode == .reset || !password.isEmpty else { wrong = String(localized: "Wpisz hasło."); focus = .password; return }
        if mode == .register, password.count < 6 {
            wrong = String(localized: "Wybierz hasło z co najmniej 6 znakami.")
            focus = .password
            return
        }
        focus = nil
        working = true
        Task {
            defer { working = false }
            do {
                switch mode {
                case .register: try await session.register(email: address, password: password)
                case .reset:
                    try await session.reset(email: address)
                    resetSent = true
                default: try await session.signIn(email: address, password: password)
                }
            } catch { wrong = error.localizedDescription }
        }
    }
}

/// The ladder of a trend, small: three places, each a step higher, the first in the colour of the app.
struct TrendSteps: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach([3, 2, 1], id: \.self) { place in
                let height = [72.0, 54.0, 36.0][place - 1]
                VStack {
                    Text(verbatim: "\(place)").font(.heading(place == 1 ? 18 : 15))
                        .foregroundStyle(place == 1 ? Color.white : Color.textPrimary)
                        .padding(.top, 6)
                    Spacer(minLength: 0)
                }
                .frame(width: 68, height: up ? height : 26)
                .background(place == 1 ? Color.brand : Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.72).delay(0.12 * Double(3 - place) + 0.15), value: up)
            }
        }
        .frame(height: 72, alignment: .bottom)
        .onAppear { up = true }
        .accessibilityHidden(true)
    }
}
