import SwiftUI
import AuthenticationServices
import CryptoKit

struct AuthView: View {
    private enum Mode {
        case signIn, register, reset

        var title: LocalizedStringKey {
            switch self {
            case .signIn: "Zaloguj się"
            case .register: "Utwórz konto"
            case .reset: "Odzyskaj dostęp"
            }
        }
    }

    private enum Field: Hashable { case name, handle, email, password, confirmation }

    @EnvironmentObject private var session: AppSession
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focus: Field?
    @State private var entering = false
    @State private var mode = Mode.signIn
    @State private var name = ""
    @State private var handle = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var isWorking = false
    @State private var problem: String?
    @State private var resetSent = false
    @State private var nonce = ""

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 760 && !typeSize.isAccessibilitySize
            let welcome = session.configured && !entering
            let layout = wide ? AnyLayout(HStackLayout(spacing: 64)) : AnyLayout(VStackLayout(spacing: welcome ? min(152, proxy.size.height * 0.18) : 36))
            ScrollView {
                layout {
                    VStack(alignment: welcome ? .center : .leading, spacing: 16) {
                        Wordmark().frame(width: wide || welcome ? 212 : 148, height: wide || welcome ? 53 : 37)
                        if welcome {
                            Text("Jedno zdjęcie. Cała chwila.")
                                .font(.subheadline.weight(.medium)).foregroundStyle(Color.textSecondary)
                        }
                    }
                    .frame(maxWidth: wide ? 340 : .infinity, alignment: wide || welcome ? .center : .leading)
                    VStack(alignment: .leading, spacing: 18) {
                        if welcome {
                            primaryButton("Zaloguj się") { changeMode(.signIn); entering = true }
                            Button {
                                changeMode(.register)
                                entering = true
                            } label: {
                                Text("Utwórz konto").font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(Color.surface, in: Capsule())
                                    .overlay { Capsule().strokeBorder(Color.hairline) }
                            }
                            .buttonStyle(.plain)
                            appleButton
                        } else if session.configured {
                            credentials
                        } else {
                            ContentUnavailableView("Brak konfiguracji konta", systemImage: "icloud.slash",
                                description: Text("Zainstaluj aktualne wydanie z TestFlight."))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: wide ? 840 : 400)
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color.canvas.ignoresSafeArea())
        .tint(Color.brand)
        .alert("Nie udało się dokończyć", isPresented: Binding(
            get: { problem != nil }, set: { if !$0 { problem = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
        .alert("Sprawdź pocztę", isPresented: $resetSent) {
            Button("Wróć do logowania") { changeMode(.signIn) }
        } message: {
            Text("Jeśli istnieje konto z tym adresem, otrzymasz wiadomość z linkiem do ustawienia nowego hasła.")
        }
    }

    private var appleButton: some View {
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
                isWorking = true
                Task {
                    defer { isWorking = false }
                    do { try await session.signInWithApple(idToken: token, rawNonce: raw, fullName: credential.fullName) }
                    catch { problem = error.localizedDescription }
                }
            case .failure(let error):
                if (error as? ASAuthorizationError)?.code != .canceled { problem = error.localizedDescription }
            }
        }
        .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
        .frame(height: 50)
        .clipShape(Capsule())
        .disabled(isWorking)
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

    @ViewBuilder private var credentials: some View {
        Text(mode.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
        if mode == .reset {
            Text("Podaj adres e-mail powiązany z kontem, aby otrzymać link do zmiany hasła.")
                .foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 14) {
            if mode == .register { profileFields }
            entry("Adres e-mail") {
                TextField("E-mail", text: $email)
                    .textContentType(mode == .signIn ? .username : .emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .email)
                    .submitLabel(mode == .reset ? .send : .next)
                    .onSubmit {
                        if mode == .reset { submit() } else { focus = .password }
                    }
            }
            if mode != .reset { passwordFields }
        }
        .disabled(isWorking)
        if mode == .signIn {
            Button("Nie pamiętam hasła") { changeMode(.reset) }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
                .disabled(isWorking)
        }
        primaryButton(mode == .reset ? LocalizedStringKey("Wyślij link") : mode.title, action: submit)
        if mode != .reset { appleButton }
        Button(mode == .signIn ? LocalizedStringKey("Utwórz konto") : LocalizedStringKey("Wróć do logowania")) {
            changeMode(mode == .signIn ? .register : .signIn)
        }
        .font(.subheadline.weight(.semibold))
        .frame(maxWidth: .infinity, minHeight: 44)
        .disabled(isWorking)
    }

    @ViewBuilder private var profileFields: some View {
        entry("Nazwa profilu") {
            TextField("Imię lub pseudonim", text: $name)
                .textContentType(.name)
                .textInputAutocapitalization(.words)
                .focused($focus, equals: .name)
                .submitLabel(.next)
                .onSubmit { focus = .handle }
        }
        entry("Nazwa użytkownika") {
            HStack(spacing: 2) {
                Text("@").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Nazwa użytkownika", text: $handle)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.asciiCapable)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .handle)
                    .submitLabel(.next)
                    .onSubmit { focus = .email }
            }
        }
        Text("Do 30 znaków. Użyj liter a–z, cyfr, kropek lub podkreśleń.")
            .font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var passwordFields: some View {
        entry("Hasło") {
            SecureField(mode == .register ? LocalizedStringKey("Co najmniej 6 znaków") : LocalizedStringKey("Hasło"), text: $password)
                .textContentType(mode == .register ? .newPassword : .password)
                .focused($focus, equals: .password)
                .submitLabel(mode == .register ? .next : .go)
                .onSubmit {
                    if mode == .register { focus = .confirmation } else { submit() }
                }
        }
        if mode == .register {
            entry("Powtórz hasło") {
                SecureField("Powtórz hasło", text: $confirmation)
                    .textContentType(.newPassword)
                    .focused($focus, equals: .confirmation)
                    .submitLabel(.go)
                    .onSubmit { submit() }
            }
        }
    }

    private func entry<Content: View>(_ title: LocalizedStringKey, @ViewBuilder field: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.medium))
            field()
                .textFieldStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.hairline) }
                .accessibilityLabel(title)
        }
    }

    private func primaryButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                if isWorking { RaulsLoader(ink: .white) }
                Text(title).font(.headline)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(PrimaryButton())
        .disabled(isWorking)
    }

    private func changeMode(_ target: Mode) {
        focus = nil
        password = ""
        confirmation = ""
        mode = target
    }

    private func submit() {
        guard session.configured, !isWorking else { return }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = normalizedHandle(handle)
        if mode == .register {
            guard (1...50).contains(displayName.count) else {
                problem = String(localized: "Nazwa profilu musi zawierać od 1 do 50 znaków.")
                return
            }
            guard validCloudHandle(username) else {
                problem = String(localized: "Wybierz inną nazwę użytkownika. Użyj od 1 do 30 liter a–z, cyfr, kropek lub podkreśleń.")
                return
            }
        }
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts.contains(where: { $0.isEmpty }), !address.contains(where: { $0.isWhitespace }) else {
            problem = String(localized: "Podaj prawidłowy adres e-mail.")
            return
        }
        guard mode == .reset || !password.isEmpty else { problem = String(localized: "Wpisz hasło."); return }
        if mode == .register {
            guard password.count >= 6 else { problem = String(localized: "Wybierz hasło z co najmniej 6 znakami."); return }
            guard password == confirmation else { problem = String(localized: "Wpisane hasła nie są identyczne."); return }
        }
        focus = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                switch mode {
                case .signIn:
                    try await session.signIn(email: address, password: password)
                case .register:
                    try await session.register(name: displayName, handle: username, email: address, password: password)
                case .reset:
                    try await session.reset(email: address)
                    resetSent = true
                }
                password = ""
                confirmation = ""
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
