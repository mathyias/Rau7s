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

private enum DiscoverScope: String, CaseIterable, Identifiable {
    case all = "Wszystko"
    case people = "Osoby"
    case posts = "Posty"
    var id: String { rawValue }
}

struct FriendsView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var search = ""
    @State private var scope = DiscoverScope.all
    @FocusState private var searching: Bool

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var results: [Person] {
        let term = query
        return store.people.filter { person in
            person != store.viewer && (term.isEmpty ||
                store.name(person).localizedCaseInsensitiveContains(term) ||
                store.handle(person).localizedCaseInsensitiveContains(term))
        }
    }

    /// Photos from other people, matching the search when there is one. Newest first.
    private var discoverable: [Post] {
        let term = query
        return store.posts.filter { post in
            post.author != store.viewer && (term.isEmpty ||
                post.caption.localizedCaseInsensitiveContains(term) ||
                store.name(post.author).localizedCaseInsensitiveContains(term) ||
                store.handle(post.author).localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        let matches = results
        let posts = discoverable
        VStack(spacing: 0) {
            searchBar
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    if scope != .people {
                        if !posts.isEmpty {
                            if scope == .all && query.isEmpty { SectionTitle(title: "Dla Ciebie", count: posts.count) }
                            else if !query.isEmpty { SectionTitle(title: "Posty", count: posts.count) }
                            Mosaic(posts: posts)
                        } else if scope == .posts {
                            empty("Brak postów", query.isEmpty ? "Gdy inni dodadzą zdjęcia, znajdziesz je tutaj." : "Nic nie pasuje do „\(query)”.")
                        }
                    }
                    if scope != .posts {
                        if matches.isEmpty {
                            if scope == .people || posts.isEmpty {
                                empty("Brak osób", query.isEmpty ? "Gdy inne osoby dołączą do Rauls, znajdziesz je tutaj." : "Nikt nie pasuje do „\(query)”.")
                            }
                        } else {
                            people(matches, relation: .incoming, title: "Zaproszenia")
                            people(matches, relation: .stranger, title: "Osoby w Rauls")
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
                }
                .frame(maxWidth: 940, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.top, 8).padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(NightBackdrop())
        .toolbar(.hidden, for: .navigationBar)
        .tint(Color.brand)
    }

    /// A fixed search field and scope pills: nothing slides, collapses or overlaps the content.
    private var searchBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Szukaj osób i postów", text: $search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($searching)
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityLabel("Wyczyść wyszukiwanie")
                }
            }
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.hairline) }
            HStack(spacing: 6) {
                ForEach(DiscoverScope.allCases) { item in
                    let on = scope == item
                    Button { scope = item } label: {
                        Text(item.rawValue).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).frame(minHeight: 34)
                            .foregroundStyle(on ? Color.canvas : Color.textPrimary)
                            .background(on ? Color.textPrimary : Color.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
    }

    private func empty(_ title: String, _ detail: String) -> some View {
        ContentUnavailableView(title, systemImage: "magnifyingglass", description: Text(detail))
            .frame(maxWidth: .infinity)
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
            case .stranger where !store.acceptsInvites(person):
                Text("Zaproszenia wyłączone")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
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

private enum ProfileTab: Hashable { case gallery, saved, frames }

private struct FrameRoute: Identifiable {
    let post: String
    let frame: Int
    var id: String { "\(post)#\(frame)" }
}

struct ProfileView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var tab = ProfileTab.gallery
    @State private var frameViewer: FrameRoute?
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
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink { NotificationsView() } label: {
                        Image(systemName: store.notifications.unreadCount > 0 ? "bell.badge" : "bell")
                    }
                    .accessibilityLabel(store.notifications.unreadCount > 0
                                        ? "Powiadomienia, nowe: \(store.notifications.unreadCount)" : "Powiadomienia")
                    NavigationLink { SettingsView() } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Ustawienia")
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if store.isBlocked(person) {
                            Button("Odblokuj \(store.handle(person))") { setBlocked(false) }
                        } else {
                            Button("Zablokuj \(store.handle(person))", role: .destructive) { blocking = true }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("Więcej")
                }
            }
        }
        .confirmationDialog("Zablokować \(store.handle(person))?", isPresented: $blocking, titleVisibility: .visible) {
            Button("Zablokuj", role: .destructive) { setBlocked(true) }
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text("Ta osoba nie wyśle Ci zaproszenia ani wiadomości, a jej posty znikną z Twojego feedu. Znajomość zostanie zakończona.")
        }
    }

    private func setBlocked(_ value: Bool) {
        Task {
            do { try await store.setBlocked(person, value) }
            catch { store.problem = error.localizedDescription }
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var blocking = false

    @ViewBuilder private func gallery(_ posts: [Post]) -> some View {
        // Only the owner and accepted friends are offered the RAULS frames; everyone else sees no trace of them.
        let canSeeFrames = isOwn || store.relation(to: person) == .friend
        let current: ProfileTab = (tab == .frames && !canSeeFrames) || (tab == .saved && !isOwn) ? .gallery : tab
        let shown = current == .saved ? store.posts.filter { $0.saved(by: store.viewer) } : posts
        VStack(alignment: .leading, spacing: 16) {
            if isOwn || canSeeFrames { tabBar(current, canSeeFrames: canSeeFrames) }
            if current == .frames {
                framesList(posts)
            } else if shown.isEmpty {
                VStack(spacing: 10) {
                    Text(current == .saved ? "Brak zapisanych zdjęć" : "Brak zdjęć").font(.headline)
                    if current == .saved {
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
        .fullScreenCover(item: $frameViewer) { route in
            Viewer(id: route.post, initialFrame: route.frame, showFrames: true)
        }
    }

    /// The RAULS frames of each post: -2, -1, the main photo, +1, +2, raw and unedited.
    @ViewBuilder private func framesList(_ posts: [Post]) -> some View {
        let rows = posts.compactMap { post -> (Post, [URL])? in
            let frames = store.film(post)
            return frames.count == 4 ? (post, frames) : nil
        }
        if rows.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "film").font(.system(size: 30, weight: .light))
                    .foregroundStyle(Color.textSecondary)
                Text("Brak klatek do pokazania").font(.headline)
                Text("Klatki sprzed i po zdjęciu pojawią się tu, gdy będą dostępne.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(rows, id: \.0.id) { post, frames in
                    VStack(alignment: .leading, spacing: 8) {
                        if !post.caption.isEmpty {
                            Text(post.caption).font(.subheadline).lineLimit(2)
                                .foregroundStyle(Color.textSecondary)
                        }
                        FrameStrip(frames: frames, selected: nil, published: store.photo(post)) { index in
                            frameViewer = FrameRoute(post: post.id, frame: index)
                        }
                        .aspectRatio(5.2, contentMode: .fit)
                    }
                }
            }
        }
    }

    private var header: some View {
        let authored = store.posts.filter { $0.author == person }
        let friends = store.people.filter { store.relation(to: $0) == .friend }.count
        let received = authored.reduce(0) { $0 + $1.likeCount }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                Avatar(person: person, size: 76)
                HStack(spacing: 0) {
                    metric("Posty", authored.count)
                    if isOwn { metric("Znajomi", friends) }
                    metric("Polubienia", received)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name(person)).font(.headline)
                Text(store.handle(person)).font(.subheadline).foregroundStyle(Color.textSecondary)
                let bio = store.bio(person)
                if !bio.isEmpty {
                    Text(bio).font(.subheadline).padding(.top, 4).textSelection(.enabled)
                }
            }
            if isOwn {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { profileActions }.fixedSize(horizontal: true, vertical: false)
                    VStack(spacing: 10) { profileActions }
                }
                .buttonStyle(SoftButton())
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { otherActions }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 10) { otherActions }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var otherActions: some View {
        RelationshipControls(person: person)
        if store.canMessage(person) || store.messaging.thread(with: person) != nil {
            NavigationLink(value: Route.chat(person)) {
                Label("Napisz", systemImage: "bubble.left")
            }
            .buttonStyle(SoftButton())
        }
    }

    /// Plain text tabs with a thin underline: no boxes, nothing competing with the photos.
    private func tabBar(_ current: ProfileTab, canSeeFrames: Bool) -> some View {
        HStack(spacing: 22) {
            tabButton("Galeria", .gallery, current)
            if isOwn { tabButton("Zapisane", .saved, current) }
            if canSeeFrames { tabButton("RAULS", .frames, current) }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private func tabButton(_ title: String, _ value: ProfileTab, _ current: ProfileTab) -> some View {
        Button { tab = value } label: {
            Text(title)
                .font(.subheadline.weight(current == value ? .semibold : .regular))
                .foregroundStyle(current == value ? Color.textPrimary : Color.textSecondary)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) {
                    if current == value { Rectangle().fill(Color.textPrimary).frame(height: 2) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(current == value ? .isSelected : [])
    }

    private func metric(_ label: String, _ count: Int) -> some View {
        VStack(spacing: 2) {
            Text(count, format: .number.notation(.compactName)).font(.headline.monospacedDigit())
            Text(label).font(.caption).foregroundStyle(Color.textSecondary)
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

private struct MosaicWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Photos in a rhythm instead of a uniform grid: one large tile with two small ones, then a row of three.
private struct Mosaic: View {
    @EnvironmentObject private var store: SocialStore
    let posts: [Post]
    private let gap: CGFloat = 3

    @State private var width: CGFloat = 0

    var body: some View {
        let unit = max(0, (width - gap * 2) / 3)
        VStack(spacing: gap) {
            ForEach(Array(stride(from: 0, to: posts.count, by: 6)), id: \.self) { start in
                let group = Array(posts[start..<min(start + 6, posts.count)])
                feature(group, unit: unit, flip: (start / 6) % 2 == 1)
                if group.count > 3 { row(Array(group[3...]), unit: unit) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: MosaicWidthKey.self, value: proxy.size.width)
            }
        }
        .onPreferenceChange(MosaicWidthKey.self) { width = $0 }
    }

    @ViewBuilder private func feature(_ group: [Post], unit: CGFloat, flip: Bool) -> some View {
        let big = unit * 2 + gap
        if group.count >= 3 {
            HStack(spacing: gap) {
                if flip { smalls(group[1], group[2], unit: unit) }
                tile(group[0], width: big, height: big)
                if !flip { smalls(group[1], group[2], unit: unit) }
            }
        } else {
            row(group, unit: unit)
        }
    }

    private func smalls(_ first: Post, _ second: Post, unit: CGFloat) -> some View {
        VStack(spacing: gap) {
            tile(first, width: unit, height: unit)
            tile(second, width: unit, height: unit)
        }
    }

    private func row(_ group: [Post], unit: CGFloat) -> some View {
        HStack(spacing: gap) {
            ForEach(group) { post in tile(post, width: unit, height: unit) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tile(_ post: Post, width: CGFloat, height: CGFloat) -> some View {
        NavigationLink(value: Route.post(post.id)) {
            Photo(url: store.photo(post), maxSide: 700)
                .frame(width: width, height: height)
                .clipped()
                .background(Color.surface)
                .overlay(alignment: .bottomLeading) {
                    if post.likeCount > 0 {
                        Label("\(post.likeCount)", systemImage: "heart.fill")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(.black.opacity(0.45), in: Capsule())
                            .padding(6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(post.caption.isEmpty ? "Zdjęcie \(store.handle(post.author))" : post.caption)
    }
}

private struct PhotoGrid<Content: View>: View {
    @EnvironmentObject private var store: SocialStore
    let posts: [Post]
    let cell: (Post, Photo) -> Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 3)], spacing: 3) {
            ForEach(posts) { post in
                cell(post, Photo(url: store.photo(post), maxSide: 500))
                    .aspectRatio(4 / 5, contentMode: .fit)
                    .background(Color.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .buttonStyle(.plain)
    }
}

struct ProfileEditor: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State var name: String
    @State var handle: String
    @State var bio: String
    @State var avatarPostID: String?
    @State private var error: String?
    @State private var saving = false

    private var posts: [Post] { store.posts.filter { $0.author == store.viewer } }

    init(name: String, handle: String, bio: String, avatarPostID: String?) {
        _name = State(initialValue: name)
        _handle = State(initialValue: handle)
        _bio = State(initialValue: bio)
        _avatarPostID = State(initialValue: avatarPostID)
    }

    var body: some View {
        Form {
            avatarSection
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Nazwa profilu").font(.caption).foregroundStyle(.secondary)
                    TextField("Imię i nazwisko", text: $name)
                        .textInputAutocapitalization(.words)
                        .disabled(store.nameUnlocks != nil)
                    if let unlock = store.nameUnlocks {
                        Text("Nazwę możesz zmienić raz na 30 dni. Następna zmiana: \(unlock.formatted(date: .long, time: .omitted)).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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
