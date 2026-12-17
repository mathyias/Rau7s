import SwiftUI

private struct IdentityRow: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person

    var body: some View {
        HStack(spacing: 12) {
            Avatar(person: person, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name(person)).font(.subheadline.weight(.semibold))
                Text(store.handle(person)).font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct FriendsView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var search = ""

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var results: [Person] {
        let term = query
        return store.people.filter { person in
            person != store.viewer && (term.isEmpty ||
                store.name(person).localizedCaseInsensitiveContains(term) ||
                store.handle(person).localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        let matches = results
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if matches.isEmpty {
                    if query.isEmpty {
                        ContentUnavailableView("Brak innych profili", systemImage: "person.2",
                            description: Text("Gdy inne osoby dołączą do RAU7S, znajdziesz je tutaj."))
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                } else {
                    people(matches, relation: .incoming, title: "Zaproszenia")
                    people(matches, relation: .stranger, title: "Osoby na RAU7S")
                    people(matches, relation: .friend, title: "Twoi znajomi")
                    people(matches, relation: .sent, title: "Wysłane zaproszenia")
                    Label {
                        Text("Po wzajemnej akceptacji zaproszenia znajomi widzą klatki przed i po. Usunięcie znajomego odbiera ten dostęp.")
                    } icon: {
                        Image(systemName: "lock")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 940, alignment: .leading)
            .padding(20)
        }
        .background(NightBackdrop())
        .navigationTitle("Odkrywaj")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Wyszukaj po nazwie lub @loginie")
        .scrollDismissesKeyboard(.interactively)
        .tint(Color.brand)
    }

    @ViewBuilder
    private func people(_ matches: [Person], relation: Relation, title: String) -> some View {
        let group = matches.filter { store.relation(to: $0) == relation }
        if !group.isEmpty {
            SectionTitle(title: title, count: group.count)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 24)], spacing: 6) {
                ForEach(group) { person in
                    HStack(spacing: 10) {
                        NavigationLink(value: Route.profile(person)) {
                            IdentityRow(person: person).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        RelationshipControls(person: person)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }
}

private struct SectionTitle: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.headline)
            Text(count, format: .number)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct RelationshipControls: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var removing = false
    let person: Person

    var body: some View {
        Group {
            switch store.relation(to: person) {
            case .stranger:
                Button("Zaproś") { store.setRelation(.sent, to: person) }
                    .buttonStyle(PrimaryButton())
                    .accessibilityLabel("Zaproś do znajomych")
            case .sent:
                Button("Wysłano") { store.setRelation(.stranger, to: person) }
                    .buttonStyle(SoftButton())
                    .accessibilityLabel("Cofnij zaproszenie")
            case .incoming:
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Button("Akceptuj") { store.setRelation(.friend, to: person) }
                        .buttonStyle(PrimaryButton())
                    Button("Odrzuć") { store.setRelation(.stranger, to: person) }
                        .buttonStyle(SoftButton())
                }
            case .friend:
                friendMenu
            }
        }
        .font(.subheadline.weight(.semibold))
    }

    private var friendMenu: some View {
        Menu {
            Button(role: .destructive) { removing = true } label: {
                Label("Usuń ze znajomych", systemImage: "person.badge.minus")
            }
        } label: {
            HStack(spacing: 6) {
                Text("Znajomi")
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .foregroundStyle(Color.primary)
            .background(Color.surface, in: Capsule())
            .overlay { Capsule().strokeBorder(Color.hairline) }
        }
        .accessibilityHint("Usuń ze znajomych")
        .confirmationDialog("Usunąć \(store.handle(person)) ze znajomych?",
                            isPresented: $removing, titleVisibility: .visible) {
            Button("Usuń ze znajomych", role: .destructive) {
                store.setRelation(.stranger, to: person)
            }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text("Oboje stracicie dostęp do swoich klisz RAULS.")
        }
    }
}

struct ProfileView: View {
    @EnvironmentObject private var store: SocialStore
    @EnvironmentObject private var session: AppSession
    @State private var signingOut = false
    @State private var signOutError: String?
    @State private var showSaved = false
    let person: Person

    private var isOwn: Bool { person == store.viewer }

    var body: some View {
        let posts = store.posts.filter { $0.author == person }
        GeometryReader { proxy in
            let wide = proxy.size.width >= 720 && !typeSize.isAccessibilitySize
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                              : AnyLayout(VStackLayout(spacing: 24))
            ScrollView {
                layout {
                    header.frame(maxWidth: wide ? min(340, proxy.size.width * 0.34) : .infinity)
                    gallery(posts).frame(maxWidth: .infinity)
                }
                .frame(maxWidth: wide ? 1120 : 680)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
        }
        .background(NightBackdrop())
        .navigationTitle(isOwn ? "Twój profil" : "Profil")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Color.brand)
        .toolbar {
            if isOwn {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) { signingOut = true } label: {
                            Label(exitLabel, systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("Więcej")
                    .confirmationDialog("Wylogować się z konta?",
                                        isPresented: $signingOut, titleVisibility: .visible) {
                        Button(exitLabel, role: .destructive) {
                            do { try session.signOut() }
                            catch { signOutError = error.localizedDescription }
                        }
                        Button("Anuluj", role: .cancel) {}
                    }
                }
            }
        }
        .alert("Nie udało się wylogować", isPresented: Binding(
            get: { signOutError != nil }, set: { if !$0 { signOutError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(signOutError ?? "") }
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder private func gallery(_ posts: [Post]) -> some View {
        let shown = isOwn && showSaved ? store.posts.filter { $0.saved(by: store.viewer) } : posts
        VStack(alignment: .leading, spacing: 16) {
            if isOwn {
                Picker("Widok", selection: $showSaved) {
                    Text("Galeria").tag(false)
                    Text("Zapisane").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if shown.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: showSaved ? "bookmark" : "camera").font(.system(size: 30, weight: .light))
                        .foregroundStyle(Color.textSecondary)
                    Text(showSaved ? "Brak zapisanych zdjęć" : "Brak zdjęć").font(.headline)
                    if showSaved {
                        Text("Stuknij zakładkę przy zdjęciu, by móc do niego wrócić.")
                            .font(.subheadline).foregroundStyle(Color.textSecondary)
                            .multilineTextAlignment(.center)
                    } else if isOwn {
                        Text("Po publikacji Twoje zdjęcia pojawią się tutaj.")
                            .font(.subheadline).foregroundStyle(Color.textSecondary)
                            .multilineTextAlignment(.center)
                        Button("Zrób pierwsze zdjęcie") { store.openCamera() }
                            .buttonStyle(PrimaryButton())
                            .padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .accessibilityElement(children: .contain)
            } else {
                PhotoGrid(posts: shown) { post, thumbnail in
                    NavigationLink(value: Route.post(post.id)) { thumbnail }
                        .accessibilityLabel(post.caption.isEmpty ? "Otwórz zdjęcie" : post.caption)
                }
            }
        }
    }

    private var exitLabel: String { "Wyloguj się" }

    private var header: some View {
        let authored = store.posts.filter { $0.author == person }
        let friends = store.people.filter { store.relation(to: $0) == .friend }.count
        let received = authored.reduce(0) { $0 + $1.likeCount }
        return VStack(spacing: 16) {
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Color.white.opacity(0.16), Color.surface, Color.canvas],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(Color.hairline, lineWidth: 1))
                Avatar(person: person, size: 96)
                    .padding(4)
                    .background(Color.canvas, in: Circle())
                    .overlay { Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 2) }
                    .offset(y: 48)
            }
            .padding(.bottom, 48)
            VStack(spacing: 4) {
                Text(store.name(person)).font(.title2.bold())
                Text(store.handle(person)).font(.subheadline).foregroundStyle(Color.textSecondary)
                let bio = store.bio(person)
                if !bio.isEmpty {
                    Text(bio).font(.subheadline).foregroundStyle(Color.textPrimary.opacity(0.85))
                        .multilineTextAlignment(.center).padding(.top, 6).textSelection(.enabled)
                }
            }
            HStack(spacing: 0) {
                metric("Posty", authored.count)
                Divider().frame(height: 28)
                if isOwn {
                    metric("Znajomi", friends)
                    Divider().frame(height: 28)
                }
                metric("Polubienia", received)
            }
            .padding(.vertical, 14)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.hairline, lineWidth: 1))
            if isOwn {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { profileActions }.fixedSize(horizontal: true, vertical: false)
                    VStack(spacing: 10) { profileActions }
                }
                .buttonStyle(SoftButton())
            } else {
                RelationshipControls(person: person)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func metric(_ label: String, _ count: Int) -> some View {
        VStack(spacing: 3) {
            Text(count, format: .number.notation(.compactName)).font(.title3.weight(.bold).monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var profileActions: some View {
        NavigationLink("Edytuj profil") {
            ProfileEditor(name: store.name(person), handle: String(store.handle(person).dropFirst()),
                          bio: store.bio(person), avatarPostID: store.avatarPostID(person))
        }

    }
}

private struct PhotoGrid<Content: View>: View {
    @EnvironmentObject private var store: SocialStore
    let posts: [Post]
    let cell: (Post, Photo) -> Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
            ForEach(posts) { post in
                cell(post, Photo(url: store.photo(post), maxSide: 600))
                    .aspectRatio(4 / 5, contentMode: .fit)
                    .background(Color.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        if post.likeCount > 0 {
                            Label { Text(post.likeCount, format: .number.notation(.compactName)) } icon: {
                                Image(systemName: "heart.fill")
                            }
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(8)
                            .allowsHitTesting(false)
                        }
                    }
            }
        }
        .buttonStyle(.plain)
    }
}

private struct ProfileEditor: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State var name: String
    @State var handle: String
    @State var bio: String
    @State var avatarPostID: String?
    @State private var error: String?
    @State private var saving = false

    private var posts: [Post] { store.posts.filter { $0.author == store.viewer } }

    var body: some View {
        Form {
            avatarSection
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nazwa profilu").font(.caption).foregroundStyle(.secondary)
                    TextField("Imię i nazwisko", text: $name)
                        .textInputAutocapitalization(.words)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nazwa użytkownika").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 2) {
                        Text("@").foregroundStyle(.secondary)
                        TextField("Nazwa użytkownika", text: $handle)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                }
            } footer: {
                Text("Nazwa profilu może mieć 50 znaków. W nazwie użytkownika możesz użyć do 30 znaków z literami a–z, cyframi, kropkami i podkreśleniami.")
            }
            Section {
                TextField("Napisz coś o sobie", text: $bio, axis: .vertical)
                    .lineLimit(3...6)
            } header: {
                Text("O mnie")
            } footer: {
                Text("\(bio.count) / 160")
                    .monospacedDigit()
                    .foregroundStyle(bio.count > 160 ? Color.red : Color.secondary)
            }
        }
        .disabled(saving)
        .navigationBarBackButtonHidden(saving)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Edytuj profil")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving {
                    ProgressView().accessibilityLabel("Zapisywanie profilu")
                } else {
                    Button("Zapisz", action: save)
                }
            }
        }
        .alert("Nie udało się zapisać profilu", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private var avatarSection: some View {
        Section {
            if posts.isEmpty {
                Text("Po publikacji możesz wybrać zdjęcie profilowe ze swoich postów.")
                    .foregroundStyle(.secondary)
            } else {
                NavigationLink {
                    AvatarPicker(posts: posts, selection: $avatarPostID)
                } label: {
                    HStack(spacing: 16) {
                        if let selected = posts.first(where: { $0.id == avatarPostID }) {
                            Photo(url: store.photo(selected), maxSide: 200)
                                .frame(width: 56, height: 56)
                                .clipShape(Circle())
                        } else {
                            Image(systemName: "person.fill")
                                .font(.title2)
                                .frame(width: 56, height: 56)
                                .background(Color.surface, in: Circle())
                        }
                        Text("Wybierz z postów")
                    }
                }
            }
            if avatarPostID != nil {
                Button("Usuń zdjęcie profilowe", role: .destructive) { avatarPostID = nil }
            }
        } header: {
            Text("Zdjęcie profilowe")
        }
    }

    private func save() {
        guard !saving else { return }
        let username = normalizedHandle(handle)
        if !validCloudHandle(username) {
            error = "Użyj od 1 do 30 liter a–z, cyfr, kropek lub podkreśleń."
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await store.updateProfile(name: name, handle: username, bio: bio, avatarPostID: avatarPostID)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

private struct AvatarPicker: View {
    @Environment(\.dismiss) private var dismiss
    let posts: [Post]
    @Binding var selection: String?

    var body: some View {
        ScrollView {
            PhotoGrid(posts: posts) { post, thumbnail in
                Button {
                    selection = post.id
                    dismiss()
                } label: {
                    thumbnail.overlay(alignment: .topTrailing) {
                        if selection == post.id {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black)
                                .padding(8)
                        }
                    }
                }
                .accessibilityLabel(post.caption.isEmpty ? "Ustaw zdjęcie profilowe" : post.caption)
                .accessibilityAddTraits(selection == post.id ? .isSelected : [])
            }
            .frame(maxWidth: 760)
            .padding(16)
        }
        .background(NightBackdrop())
        .navigationTitle("Wybierz zdjęcie")
        .navigationBarTitleDisplayMode(.inline)
    }
}
