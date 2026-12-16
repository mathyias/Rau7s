import SwiftUI

struct AccountSwitcher: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Profile są lokalne. Przełącz profil na tym urządzeniu, żeby odpowiedzieć na zaproszenie jako inna osoba.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 8)
                    ForEach(store.people) { person in
                        let selected = store.viewer == person
                        Button {
                            if !selected { store.switchAccount(to: person) }
                            dismiss()
                        } label: {
                            HStack {
                                IdentityRow(person: person)
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.title3)
                                }
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .frame(maxWidth: 520)
                .padding(20)
            }
            .background(NightBackdrop())
            .navigationTitle("Przełącz profil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anuluj") { dismiss() }
                }
            }
        }
        .tint(Color.volt)
        .presentationDetents([.height(460), .large])
        .presentationDragIndicator(.visible)
    }
}

private struct IdentityRow: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person

    var body: some View {
        HStack(spacing: 12) {
            Avatar(person: person, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name(person)).font(.headline)
                Text(store.handle(person)).font(.subheadline).foregroundStyle(.secondary)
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
                    people(matches, relation: .friend, title: "Twoi znajomi")
                    people(matches, relation: .sent, title: "Wysłane zaproszenia")
                    people(matches, relation: .stranger, title: "Pozostałe osoby")
                    Label {
                        Text("Znajomi domyślnie widzą Twoje klisze RAULS. Możesz zmienić dostęp dla każdej osoby. Prywatne klisze widzisz tylko Ty.")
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
        .navigationTitle("Znajomi")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Wyszukaj po nazwie lub @loginie")
        .scrollDismissesKeyboard(.interactively)
        .tint(Color.volt)
    }

    @ViewBuilder
    private func people(_ matches: [Person], relation: Relation, title: String) -> some View {
        let group = matches.filter { store.relation(to: $0) == relation }
        if !group.isEmpty {
            SectionTitle(title: title, count: group.count)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 305), spacing: 14)], spacing: 14) {
                ForEach(group) { person in
                    VStack(alignment: .leading, spacing: 10) {
                        NavigationLink(value: Route.profile(person)) {
                            HStack {
                                IdentityRow(person: person)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        RelationshipControls(person: person)
                    }
                    .padding(16).glassPanel(radius: 20)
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
                Button("Zaproś do znajomych") { store.setRelation(.sent, to: person) }
            case .sent:
                Button("Cofnij zaproszenie") { store.setRelation(.stranger, to: person) }
            case .incoming:
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout {
                    Button("Akceptuj") { store.setRelation(.friend, to: person) }
                    Button("Odrzuć") { store.setRelation(.stranger, to: person) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                }
            case .friend:
                friendMenu
            }
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(VoltButton())
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .frame(minHeight: 44)
    }

    private var friendMenu: some View {
        let shares = store.sharesFilm(with: person)
        return Menu {
            Button {
                store.shareFilm(!shares, with: person)
            } label: {
                Label(shares ? "Ukryj moje klisze RAULS" : "Udostępnij moje klisze RAULS",
                      systemImage: shares ? "lock" : "film")
            }
            Divider()
            Button(role: .destructive) { removing = true } label: {
                Label("Usuń ze znajomych", systemImage: "person.badge.minus")
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: shares ? "film" : "lock")
                Text(shares ? "Widzi Twoje RAULS" : "Twoje RAULS ukryte")
                Image(systemName: "chevron.down").font(.caption)
            }
        }
        .accessibilityHint("Zmień dostęp do swoich klisz lub usuń ze znajomych")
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
    @State private var switching = false
    @State private var signingOut = false
    @State private var signOutError: String?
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
                    header.padding(18).glassPanel().frame(maxWidth: wide ? min(340, proxy.size.width * 0.34) : .infinity)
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
        .tint(Color.volt)
        .sheet(isPresented: $switching) {
            if !store.isCloud { AccountSwitcher() }
        }
        .toolbar {
            if isOwn {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { signingOut = true } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                    }
                    .accessibilityLabel(exitLabel)
                    .confirmationDialog(store.isCloud ? "Wylogować się z konta?" : "Opuścić tryb lokalny?",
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
        if posts.isEmpty {
            ContentUnavailableView {
                Label("Brak zdjęć", systemImage: "photo.on.rectangle")
            } description: {
                if isOwn { Text("Po publikacji Twoje zdjęcia pojawią się tutaj.") }
            } actions: {
                if isOwn {
                    Button("Zrób pierwsze zdjęcie") { store.openCamera() }
                        .buttonStyle(VoltButton())
                        .buttonBorderShape(.capsule)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Zdjęcia", count: posts.count)
                PhotoGrid(posts: posts) { post, thumbnail in
                    NavigationLink(value: Route.post(post.id)) { thumbnail }
                        .accessibilityLabel(post.caption.isEmpty ? "Otwórz zdjęcie" : post.caption)
                }
            }
        }
    }

    private var exitLabel: String { store.isCloud ? "Wyloguj się" : "Opuść tryb lokalny" }

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                Avatar(person: person, size: 72)
                    .overlay { Circle().strokeBorder(Color.volt.opacity(0.48)) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.name(person)).font(.title3.bold())
                    Text(store.handle(person)).font(.subheadline).foregroundStyle(Color.volt)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            let bio = store.bio(person)
            if !bio.isEmpty {
                Text(bio).font(.body).padding(.top, 4).textSelection(.enabled)
            }
            let authored = store.posts.filter { $0.author == person }
            HStack(spacing: 8) {
                metric("Posty", authored.count)
                if isOwn {
                    metric("Znajomi", store.people.filter { store.relation(to: $0) == .friend }.count)
                }
                metric("Polubienia", authored.reduce(0) { $0 + $1.likeCount })
            }
            .padding(.vertical, 10)
            Divider()
            if isOwn {
                ViewThatFits(in: .horizontal) {
                    HStack { profileActions }.fixedSize(horizontal: true, vertical: false)
                    VStack { profileActions }
                }
                .padding(.top, 8)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(VoltButton())
                .buttonBorderShape(.capsule)
            } else {
                RelationshipControls(person: person).padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    private func metric(_ label: String, _ count: Int) -> some View {
        VStack(spacing: 3) {
            Text(count, format: .number.notation(.compactName)).font(.headline.monospacedDigit())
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
        if !store.isCloud {
            Button("Przełącz profil") { switching = true }
        }
    }
}

private struct PhotoGrid<Content: View>: View {
    @EnvironmentObject private var store: SocialStore
    let posts: [Post]
    let cell: (Post, Photo) -> Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 6)], spacing: 6) {
            ForEach(posts) { post in
                cell(post, Photo(url: store.photo(post), maxSide: 600))
                    .aspectRatio(4 / 5, contentMode: .fit)
                    .background(Color.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
        if store.isCloud && !validCloudHandle(username) {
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
