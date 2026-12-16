import SwiftUI

struct AuthView: View {
    private enum Mode {
        case signIn, register, reset

        var title: String {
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
                            Text("Jedno zdjęcie. Pięć klatek.")
                                .font(.subheadline.weight(.medium)).foregroundStyle(Color.silk)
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
                                    .glassPanel(radius: 15)
                            }
                            .buttonStyle(.plain)
                        } else if session.configured {
                            credentials
                        } else {
                            #if DEBUG || targetEnvironment(simulator)
                            offline
                            #else
                            ContentUnavailableView("Brak konfiguracji konta", systemImage: "icloud.slash",
                                description: Text("Zainstaluj aktualne wydanie z TestFlight."))
                            #endif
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
        .background(NightBackdrop())
        .tint(Color.silk)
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

    @ViewBuilder private var offline: some View {
        Text("Tryb lokalny").font(.title.bold()).accessibilityAddTraits(.isHeader)
        Text("Ta wersja nie ma konfiguracji Firebase. Możesz robić zdjęcia i testować profile na tym urządzeniu. Dane pozostaną na nim.")
            .foregroundStyle(.secondary)
        Label("Aby się zalogować i udostępniać zdjęcia innym osobom, zainstaluj przez TestFlight wersję z włączonym Firebase.", systemImage: "icloud.slash")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        primaryButton("Kontynuuj lokalnie") { session.useOffline() }
        DisclosureGroup("Konfiguracja dla administratora") {
            Text("Wklej XML pliku GoogleService-Info.plist do sekretu GOOGLE_SERVICE_INFO_PLIST w GitHub Actions i przygotuj nowy build. Instrukcja jest w pliku FIREBASE_SETUP.md w repozytorium.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 6)
        }
        .font(.subheadline)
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
        primaryButton(mode == .reset ? "Wyślij link" : mode.title, action: submit)
        Button(mode == .signIn ? "Utwórz konto" : "Wróć do logowania") {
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
            SecureField(mode == .register ? "Co najmniej 6 znaków" : "Hasło", text: $password)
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

    private func entry<Content: View>(_ title: String, @ViewBuilder field: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.medium))
            field()
                .textFieldStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .glassPanel(radius: 14)
                .accessibilityLabel(title)
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                if isWorking { ProgressView().tint(Color.canvas) }
                Text(title).font(.headline)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Color.canvas)
            .contentShape(Rectangle())
        }
        .buttonStyle(SilkButton())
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
                problem = "Nazwa profilu musi zawierać od 1 do 50 znaków."
                return
            }
            guard validCloudHandle(username) else {
                problem = "Wybierz inną nazwę użytkownika. Użyj od 1 do 30 liter a–z, cyfr, kropek lub podkreśleń."
                return
            }
        }
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts.contains(where: { $0.isEmpty }), !address.contains(where: { $0.isWhitespace }) else {
            problem = "Podaj prawidłowy adres e-mail."
            return
        }
        guard mode == .reset || !password.isEmpty else { problem = "Wpisz hasło."; return }
        if mode == .register {
            guard password.count >= 6 else { problem = "Wybierz hasło z co najmniej 6 znakami."; return }
            guard password == confirmation else { problem = "Wpisane hasła nie są identyczne."; return }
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
