import AuthenticationServices
import SwiftUI
import PhotosUI
import FirebaseAuth
import FirebaseFirestore

/// The first time somebody signs in: who they are, their picture, notifications, and how the app works. The profile is saved
/// after the picture, so whoever leaves later finds the app ready.
struct SetupView: View {
    private enum Step: Int, CaseIterable { case name, picture, news, key, guide }
    private enum Field: Hashable { case name, nick, bio }
    private enum Nick: Equatable { case empty, invalid, checking, free, taken, unknown }

    @EnvironmentObject private var session: AppSession
    @FocusState private var focus: Field?
    @State private var step = Step.name
    @State private var forward = true
    @State private var name = ""
    @State private var handle = ""
    /// The nick follows the name until somebody writes one of their own.
    @State private var ownNick = false
    @State private var nick = Nick.empty
    @State private var bio = ""
    @State private var picked: PhotosPickerItem?
    @State private var choosing = false
    @State private var picture: UIImage?
    @State private var data: Data?
    @State private var cropping: CropItem?
    @State private var loading = false
    @State private var working = false
    @State private var saved = false
    @State private var problem: String?
    @Environment(\.authorizationController) private var authorization
    /// Somebody who came with a passkey, or has made one just now, is not asked for another.
    @State private var keyed = false

    private var steps: [Step] { Step.allCases.filter { $0 != .key || !keyed } }

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    ForEach(steps, id: \.self) { item in
                        Capsule().fill(item.rawValue <= step.rawValue ? Color.brand : Color.hairline).frame(height: 4)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 12)
                .accessibilityElement()
                .accessibilityLabel("Krok \((steps.firstIndex(of: step) ?? 0) + 1) z \(steps.count)")
                page
                    .id(step)
                    .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
            }
            .background(Color.canvas.ignoresSafeArea())
            .toolbarBackground(.hidden, for: .navigationBar)
            .rail {
                if step == .name {
                    Button(action: leave) { Image(systemName: "rectangle.portrait.and.arrow.right") }.accessibilityLabel("Wyloguj się")
                } else if step != .news {
                    Button { go(step == .picture ? .name : step == .guide && !keyed ? .key : .news) } label: { Image(systemName: "chevron.left") }
                        .disabled(working)
                        .accessibilityLabel("Wstecz")
                }
            }
        }
        .measuresRail()
        .notice("Twój profil", $problem)
        .photosPicker(isPresented: $choosing, selection: $picked, matching: .images, photoLibrary: .shared())
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            open(item)
        }
        .fullScreenCover(item: $cropping) { item in
            AvatarCropView(image: item.image) { keep($0) }
        }
        .task { await begin() }
        .task(id: handle) { await check() }
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .name:
            AccountPage {
                AccountTitle("Jak masz się nazywać?", "Nazwę widać przy postach. Po nicku znajdą Cię znajomi.")
            } fields: {
                VStack(alignment: .leading, spacing: 20) {
                    AccountField(title: "Nazwa wyświetlana", active: focus == .name) {
                        TextField("Imię lub pseudonim", text: $name, prompt: Text("Imię lub pseudonim").foregroundStyle(Color.textHint))
                            .textContentType(.name).textInputAutocapitalization(.words)
                            .focused($focus, equals: .name).submitLabel(.next).onSubmit { focus = .nick }
                    }
                    AccountField(title: "Nick", active: focus == .nick) {
                        HStack(spacing: 2) {
                            Text(verbatim: "@").foregroundStyle(Color.textSecondary).accessibilityHidden(true)
                            TextField("nick", text: Binding(get: { handle }, set: { new in
                                if new != handle { ownNick = true }
                                handle = String(new.lowercased().filter { !$0.isWhitespace && $0 != "@" }.prefix(30))
                            }), prompt: Text("nick").foregroundStyle(Color.textHint))
                            .textInputAutocapitalization(.never).keyboardType(.asciiCapable).autocorrectionDisabled()
                            .focused($focus, equals: .nick).submitLabel(.done)
                            sign
                        }
                    }
                    Text(advice).font(.footnote).foregroundStyle(nick == .taken || nick == .invalid ? Color.red : Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .onChange(of: name) { if !ownNick { handle = suggestedHandle(name) } }
            } actions: {
                AccountButton(title: "Dalej") { go(.picture) }
                    .disabled(!(1...50).contains(title.count) || !(nick == .free || nick == .unknown))
            }
        case .picture:
            AccountPage {
                AccountTitle("Dodaj zdjęcie", "Znajomi szybciej Cię poznają. Możesz też zrobić to później.")
            } fields: {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .bottom, spacing: 16) {
                        Button { choosing = true } label: {
                            ZStack {
                                if let picture { Image(uiImage: picture).resizable().scaledToFill() }
                                else {
                                    Color.surface
                                    Image(systemName: "camera.fill").font(.system(size: 34)).foregroundStyle(Color.textSecondary)
                                }
                                if loading { TrendyLoader(size: 46, ink: .white, glass: true) }
                            }
                            .frame(width: 148, height: 148)
                            .clipShape(Avatar.shape(148))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(picture == nil ? LocalizedStringKey("Dodaj zdjęcie") : LocalizedStringKey("Zmień zdjęcie"))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: title).font(.heading(17)).lineLimit(2)
                            Text(verbatim: "@" + handle).font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(1)
                            if picture != nil {
                                Button("Usuń zdjęcie") { picture = nil; data = nil }
                                    .font(.subheadline.weight(.semibold)).buttonStyle(.plain).frame(minHeight: 44)
                            }
                        }
                    }
                    AccountField(title: "O mnie", active: focus == .bio) {
                        TextField("Kilka słów o Tobie", text: $bio, prompt: Text("Kilka słów o Tobie").foregroundStyle(Color.textHint), axis: .vertical).lineLimit(1...4)
                            .focused($focus, equals: .bio)
                            .onChange(of: bio) { _, now in let fits = Bio.fitted(now); if fits != now { bio = fits } }
                    }
                    if Bio.size(bio) >= Bio.near {
                        Text(verbatim: "\(Bio.size(bio)) / \(Bio.most)").font(.caption.monospacedDigit())
                            .foregroundStyle(Bio.size(bio) >= Bio.most ? Color.brand : Color.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .disabled(working)
            } actions: {
                AccountButton(title: "Z galerii", look: .quiet, picture: Image(systemName: "photo.on.rectangle")) { choosing = true }
                    .disabled(working)
                AccountButton(title: picture == nil ? "Dodam później" : "Zapisz i dalej", working: working, action: save)
                    .disabled(working || loading)
            }
        case .news:
            AccountPage {
                AccountTitle("Nie przegap swojego miejsca", "Damy Ci znać, gdy ktoś strenduje Twój post, wyprzedzi Cię, skomentuje albo napisze.")
            } fields: {
                VStack(spacing: 10) {
                    news("arrow.up", "Ktoś przejął Twoje miejsce", brand: true)
                    news("bubble.fill", "Nowy komentarz pod Twoim postem")
                    news("person.fill.badge.plus", "Nowe zaproszenie do znajomych")
                }
                .accessibilityElement(children: .combine)
            } actions: {
                AccountButton(title: "Włącz powiadomienia", working: working) {
                    working = true
                    Task {
                        await PushCenter.shared.enable()
                        working = false
                        go(keyed ? .guide : .key)
                    }
                }
                AccountButton(title: "Nie teraz", look: .bare) { go(keyed ? .guide : .key) }
            }
            .disabled(working)
        case .key:
            AccountPage {
                AccountTitle(Biometry.name.map { LocalizedStringKey("Następnym razem wejdź z \($0)") } ?? "Następnym razem wejdź bez hasła",
                             "Klucz dostępu zastępuje hasło. Tworzy go iPhone, a Ty tylko potwierdzasz, że to Ty.")
            } fields: {
                VStack(spacing: 10) {
                    news(Biometry.symbol, "Bez hasła do zapamiętania", brand: true)
                    news("shield.fill", "Nikt go nie podejrzy ani nie wyłudzi")
                    news("iphone", "Działa też na Twoim następnym iPhonie")
                }
                .accessibilityElement(children: .combine)
            } actions: {
                AccountButton(title: "Dodaj klucz dostępu", working: working, action: addKey)
                AccountButton(title: "Nie teraz", look: .bare) { go(.guide) }
            }
            .disabled(working)
        case .guide:
            AccountPage {
                AccountTitle("Tak działa Trendy")
            } fields: {
                TrendGuide()
            } actions: {
                AccountButton(title: "Zaczynamy") { session.finishSetup() }
            }
        }
    }

    @ViewBuilder private var sign: some View {
        switch nick {
        case .checking: TrendyLoader(size: 22)
        case .free: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green)
        case .taken, .invalid: Image(systemName: "xmark.circle.fill").foregroundStyle(Color.red)
        case .empty, .unknown: EmptyView()
        }
    }

    private var advice: LocalizedStringKey {
        switch nick {
        case .taken: "Ten nick jest zajęty. Spróbuj innego."
        case .free: "Ten nick jest wolny."
        default: "Do 30 znaków. Użyj liter a–z, cyfr, kropek lub podkreśleń."
        }
    }

    private func news(_ symbol: String, _ text: LocalizedStringKey, brand: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(brand ? Color.white : Color.textPrimary)
                .frame(width: 44, height: 44).background(brand ? Color.brand : Color.canvas, in: Tile())
            Text(text).font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: What the steps do

    private func go(_ next: Step) {
        focus = nil
        forward = next.rawValue > step.rawValue
        withAnimation(.smooth(duration: 0.34)) { step = next }
    }

    private func addKey() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                guard try await Passkeys.add(with: authorization) else { return }
                go(.guide)
                keyed = true
            } catch { problem = error.localizedDescription }
        }
    }

    private func leave() {
        Task { do { try await session.signOut() } catch { problem = CloudFailure.describe(error) } }
    }

    private func begin() async {
        #if DEBUG
        if let screen = ScreenTour.screen, screen.hasPrefix("setup") {
            name = "Ola Nowak"
            step = screen == "setup-picture" ? .picture : screen == "setup-news" ? .news : screen == "setup-key" ? .key : screen == "setup-guide" ? .guide : .name
            return
        }
        #endif
        guard name.isEmpty, let user = Auth.auth().currentUser else { return }
        // Apple and Google hand over the name, Google a picture as well.
        if let known = user.displayName, !known.isEmpty { name = String(known.prefix(50)) }
        else { focus = .name }
        guard let url = user.photoURL, url.scheme == "https", picture == nil else { return }
        // Google gives a tiny one unless asked for more.
        let large = URL(string: url.absoluteString.replacingOccurrences(of: "=s96-c", with: "=s640-c")) ?? url
        guard let (raw, _) = try? await URLSession.shared.data(from: large), raw.count < 8 * 1024 * 1024,
              let image = AvatarImage.image(from: raw, maxSide: 640), picture == nil else { return }
        keep(image)
    }

    private func check() async {
        let wanted = normalizedHandle(handle)
        guard !wanted.isEmpty else { nick = .empty; return }
        guard validCloudHandle(wanted) else { nick = .invalid; return }
        #if DEBUG
        if ScreenTour.screen?.hasPrefix("setup") == true { nick = .free; return }
        #endif
        if saved { nick = .free; return }
        nick = .checking
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        do {
            let taken = try await Firestore.firestore().collection("handles").document(wanted).getDocument(source: .server).exists
            guard !Task.isCancelled else { return }
            // One that the app itself proposed simply gets another number.
            if taken, !ownNick { handle = String(wanted.prefix(24)) + String(Int.random(in: 10...9999)); return }
            nick = taken ? .taken : .free
        } catch {
            // Saving asks again, and says so when there is no net.
            if !Task.isCancelled { nick = .unknown }
        }
    }

    private func open(_ item: PhotosPickerItem) {
        loading = true
        Task {
            defer { loading = false }
            guard let raw = try? await item.loadTransferable(type: Data.self),
                  let image = await Task.detached(operation: { AvatarImage.image(from: raw, maxSide: 2000) }).value else {
                problem = String(localized: "Nie udało się wczytać tego zdjęcia.")
                return
            }
            cropping = CropItem(image: image)
        }
    }

    private func keep(_ image: UIImage) {
        guard let jpeg = image.jpegData(compressionQuality: 0.85) else { return }
        data = jpeg
        picture = UIImage(data: jpeg)
    }

    private func save() {
        guard !working else { return }
        focus = nil
        working = true
        Task {
            defer { working = false }
            do {
                try await session.saveNewProfile(name: name, handle: handle, bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
                                                 picture: data)
                saved = true
                go(.news)
                if let keys = try? await Passkeys.list(), !keys.isEmpty, step != .key { keyed = true }
            } catch {
                problem = CloudFailure.describe(error)
                if case LibraryError.duplicate = error { nick = .taken; go(.name) }
            }
        }
    }
}

/// How the app works, in three steps. Also in the settings, for whoever wants to see it again.
struct TrendGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            row(1, "Wrzucasz", "Zdjęcie albo film, z aparatu lub galerii. Możesz dodać tekst i piosenkę.")
            row(2, "Ktoś trenduje", "Każdy może odpowiedzieć na post swoim. Tak powstaje trend. Stuknij pomarańczowe T, żeby dołączyć.")
            row(3, "Najlepszy prowadzi", "O miejscu decydują serca i komentarze. Nie ma limitu czasu, więc pierwszego zawsze da się przebić.")
            Divider()
            hint("arrow.down", "W dół oglądasz następne posty, w bok cały trend.")
            hint("person.2.fill", "Zapraszaj znajomych. Ich posty masz w zakładce Znajomi.")
        }
    }

    private func row(_ number: Int, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(verbatim: "\(number)").font(.heading(17)).foregroundStyle(number == 3 ? Color.white : Color.textPrimary)
                .frame(width: 46, height: 46).background(number == 3 ? Color.brand : Color.surface, in: Tile())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.heading(17))
                Text(text).font(.subheadline).foregroundStyle(Color.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func hint(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(width: 46)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.textSecondary)
        .accessibilityElement(children: .combine)
    }
}
