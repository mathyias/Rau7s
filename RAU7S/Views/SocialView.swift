import SwiftUI
import PhotosUI
import ImageIO
import UIKit

private struct IdentityRow: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person

    var body: some View {
        HStack(spacing: 12) {
            Avatar(person: person, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name(person)).font(.subheadline.weight(.semibold))
                Text(store.nick(person)).font(.footnote).foregroundStyle(.secondary)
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
    /// Our tags: a search of their own, the most used first.
    case tags = "Znaczniki"
    var id: String { rawValue }
}

struct FriendsView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var search = ""
    @State private var scope = DiscoverScope.all
    @State private var tagList: [TagUsage] = []
    @State private var openedTag: String?

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What is looked for in the tag search: the word typed (the mark and anything after a space are left out).
    private var tagKey: String? {
        guard scope == .tags else { return nil }
        let word = query.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        return word.filter { $0 != Tags.marker }.lowercased()
    }

    /// Everything that uses the tag, the newest first.
    private func taggedPosts(_ tag: String) -> [Post] {
        store.posts.filter { post in
            // The whole word: the page of "kot" is not the place for "kotlet".
            Tags.tags(in: post.caption).contains(tag) || post.comments.contains { Tags.tags(in: $0.text).contains(tag) }
        }
        .sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
    }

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
        return store.feedPosts.filter { post in
            post.author != store.viewer && (term.isEmpty ||
                post.caption.localizedCaseInsensitiveContains(term) ||
                store.name(post.author).localizedCaseInsensitiveContains(term) ||
                store.handle(post.author).localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        let matches = results
        let posts = discoverable
        GeometryReader { proxy in
        let margin = FeedLayout.margin(forWidth: proxy.size.width)
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if scope == .tags { tagsContent(width: proxy.size.width, margin: margin) }
                    if scope == .all, query.isEmpty { newcomers }
                    if scope != .people, scope != .tags {
                        if !posts.isEmpty {
                            if !query.isEmpty { SectionTitle(title: "Posty") }
                            Mosaic(posts: posts, width: proxy.size.width).padding(.horizontal, -margin)
                        } else if scope == .posts {
                            empty("Brak postów", query.isEmpty ? "Gdy inni dodadzą zdjęcia, znajdziesz je tutaj." : "Nic nie pasuje do „\(query)”.")
                        }
                    }
                    if scope == .people || (scope == .all && (!query.isEmpty || posts.isEmpty)) {
                        if matches.isEmpty {
                            if scope == .people || posts.isEmpty {
                                empty("Brak osób", query.isEmpty ? "Gdy inne osoby dołączą do RAULS, znajdziesz je tutaj." : "Nikt nie pasuje do „\(query)”.")
                            }
                        } else {
                            people(matches, relation: .incoming, title: "Zaproszenia")
                            people(matches, relation: .stranger, title: "Osoby w RAULS")
                            people(matches, relation: .friend, title: "Twoi znajomi")
                            people(matches, relation: .sent, title: "Wysłane zaproszenia")
                            Label {
                                Text("Po wzajemnej akceptacji zaproszenia znajomi widzą chwilę sprzed i po zdjęciu. Usunięcie znajomego odbiera ten dostęp.")
                            } icon: {
                                Image(systemName: "lock")
                            }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, margin)
                .padding(.top, 6).padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .softHeader { searchBar(margin: margin) }
        }
        }
        .background(Color.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .tint(Color.brand)
        .task(id: tagKey) {
            tagList = []
            guard let key = tagKey else { return }
            if !key.isEmpty {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
            }
            tagList = await store.tagList(prefix: key, limit: 50)
        }
        .onChange(of: search) { _, new in
            if scope == .tags, !new.isEmpty { openedTag = nil }
        }
        .onAppear(perform: takePendingSearch)
        .onChange(of: store.pendingSearch) { _, _ in takePendingSearch() }
    }

    /// A tap on a tag elsewhere in the app has asked for this search.
    private func takePendingSearch() {
        guard let pending = store.pendingSearch else { return }
        search = ""
        scope = .tags
        openedTag = Tags.term(from: pending)
        store.pendingSearch = nil
    }

    /// People to meet, in one row above the pictures: those who invited first.
    @ViewBuilder private var newcomers: some View {
        let waiting = store.people.filter { store.relation(to: $0) == .incoming }
        let others = store.people.filter { $0 != store.viewer && store.relation(to: $0) == .stranger && !store.isBlocked($0) }
        let row = Array((waiting + others).prefix(20))
        if !row.isEmpty {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 16) {
                    ForEach(row, id: \.self) { person in
                        NavigationLink(value: Route.profile(person)) {
                            VStack(spacing: 6) {
                                Avatar(person: person, size: 62)
                                    .padding(3)
                                    .overlay {
                                        // A ring for whoever waits for an answer.
                                        if waiting.contains(person) { Circle().strokeBorder(Color.brand, lineWidth: 2) }
                                    }
                                Text(store.nick(person)).font(.caption).lineLimit(1).frame(width: 74)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 92)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    /// The tag search: the list of tags from the most used down, and the page of one tag after a tap.
    @ViewBuilder
    private func tagsContent(width: CGFloat, margin: CGFloat) -> some View {
        if let tag = openedTag {
            let posts = taggedPosts(tag)
            Button { openedTag = nil } label: {
                Label("Znaczniki", systemImage: "chevron.left").font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.plain)
            TagHeader(tag: tag)
            if posts.isEmpty {
                empty("Brak postów", "Nikt jeszcze nie użył tego znacznika.")
            } else {
                Mosaic(posts: posts, width: width).padding(.horizontal, -margin)
            }
        } else if tagList.isEmpty {
            empty("Brak znaczników", query.isEmpty
                  ? "Gdy ktoś użyje znacznika, pojawi się tutaj."
                  : "Nic nie pasuje do „\(query)”.")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(tagList) { item in
                    TagRow(item: item) { openedTag = item.name }
                }
            }
        }
    }

    /// A fixed search field and scope pills: nothing slides, collapses or overlaps the content.
    /// Wide: the scope pills on the left and a small glass search field on the right, on one line. On a narrow
    /// screen the field takes its own line above the pills.
    private func searchBar(margin: CGFloat) -> some View {
        let pills = HStack(spacing: 8) {
            GlassTabs(items: DiscoverScope.allCases.filter { $0 != .tags }.map { .init(value: $0, title: $0.rawValue) },
                      selected: scope == .tags ? nil : scope) { scope = $0 }
            // The same dot as the tag button of the comments: the letters of the name, and the 7 when chosen.
            Button { scope = .tags } label: { TagDot(lit: scope == .tags, size: 40) }
                .buttonStyle(.plain)
                .accessibilityLabel(LocalizedStringKey(DiscoverScope.tags.rawValue))
                .accessibilityAddTraits(scope == .tags ? .isSelected : [])
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                pills
                Spacer(minLength: 12)
                SearchField(text: $search, prompt: scope == .tags ? "Szukaj znacznika" : "Szukaj", tag: scope == .tags).frame(width: 230)
            }
            VStack(alignment: .leading, spacing: 10) {
                SearchField(text: $search, prompt: scope == .tags ? "Szukaj znacznika" : "Szukaj osób i postów", tag: scope == .tags)
                pills
            }
        }
        .padding(.horizontal, margin).padding(.top, 16).padding(.bottom, 6)
    }

    private func empty(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        ContentUnavailableView(title, systemImage: "magnifyingglass", description: Text(detail))
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func people(_ matches: [Person], relation: Relation, title: String) -> some View {
        let group = matches.filter { store.relation(to: $0) == relation }
        if !group.isEmpty {
            SectionTitle(title: title)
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

    var body: some View {
        Text(LocalizedStringKey(title)).font(.title3.weight(.bold))
            .accessibilityAddTraits(.isHeader)
            // Closer to what it names than to what stands above it.
            .padding(.bottom, -14)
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
        .confirmationDialog("Usunąć \(store.nick(person)) ze znajomych?",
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

struct ProfileView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var tab = ProfileTab.gallery
    let person: Person

    private var isOwn: Bool { person == store.viewer }

    init(person: Person) {
        self.person = person
        #if DEBUG
        if ScreenTour.screen == "frames" { _tab = State(initialValue: .frames) }
        #endif
    }

    var body: some View {
        let posts = store.posts.filter { $0.author == person }
        GeometryReader { proxy in
            let wide = proxy.size.width >= 720 && !typeSize.isAccessibilitySize
            if wide {
                // Unfolded: two flat segments with a hairline between them. The person on the left; the pictures,
                // saved posts and RAULS frames on the right.
                TwoSegments(leftWidth: min(360, proxy.size.width * 0.34)) {
                    ScrollView { header.padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 24) }
                        .scrollBounceBehavior(.basedOnSize)
                } right: {
                    ScrollView { gallery(posts, wide: true).padding(.top, 10).padding(.bottom, 20) }
                }
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        header.padding(.horizontal, 16)
                        gallery(posts)
                    }
                    .padding(.top, 8).padding(.bottom, 16)
                }
                .centeredTitle(isOwn ? LocalizedStringKey("Twój profil") : LocalizedStringKey("Profil"))
                }
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Color.brand)
        .toolbar {
            if isOwn {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink { editor } label: { Image(systemName: "pencil") }
                        .accessibilityLabel("Edytuj profil")
                    NavigationLink { NotificationsView() } label: {
                        Image(systemName: store.notifications.unreadCount > 0 ? "bell.badge" : "bell")
                    }
                    .accessibilityLabel(store.notifications.unreadCount > 0
                                        ? LocalizedStringKey("Powiadomienia, nowe: \(store.notifications.unreadCount)") : LocalizedStringKey("Powiadomienia"))
                    NavigationLink { SettingsView() } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Ustawienia")
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if store.isBlocked(person) {
                            Button("Odblokuj \(store.nick(person))") { setBlocked(false) }
                        } else {
                            Button("Zablokuj \(store.nick(person))", role: .destructive) { blocking = true }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("Więcej")
                }
            }
        }
        .confirmationDialog("Zablokować \(store.nick(person))?", isPresented: $blocking, titleVisibility: .visible) {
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

    @ViewBuilder private func gallery(_ posts: [Post], wide: Bool = false) -> some View {
        // Only the owner and accepted friends are offered the moments around the photos; everyone else sees no trace of them.
        let canSeeFrames = isOwn || store.relation(to: person) == .friend
        let current: ProfileTab = (tab == .frames && !canSeeFrames) || (tab == .saved && !isOwn) ? .gallery : tab
        let shown = current == .saved ? store.posts.filter { $0.saved(by: store.viewer) } : posts
        VStack(alignment: .leading, spacing: 12) {
            if isOwn || canSeeFrames { tabBar(current, canSeeFrames: canSeeFrames) }
            if current == .frames {
                framesList(posts)
            } else if shown.isEmpty {
                VStack(spacing: 10) {
                    Text(current == .saved ? LocalizedStringKey("Brak zapisanych zdjęć") : LocalizedStringKey("Brak zdjęć")).font(.headline)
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
                PhotoGrid(posts: shown, least: wide ? 150 : 112) { post, thumbnail in
                    NavigationLink(value: Route.card(post.id)) { thumbnail }
                        .accessibilityLabel(post.caption.isEmpty ? String(localized: "Otwórz zdjęcie") : post.caption)
                }
            }
        }
    }

    /// The moments around the photos, playing where they stand. Older posts have single frames instead of a recording;
    /// they move in the same way.
    @ViewBuilder private func framesList(_ posts: [Post]) -> some View {
        let moving = posts.filter { store.live($0) != nil || store.film($0).count == 4 }
        if moving.isEmpty {
            VStack(spacing: 10) {
                Wordmark().frame(width: 96, height: 24)
                    .foregroundStyle(Color.textSecondary)
                Text("Brak momentów RAULS").font(.headline)
                Text("Każde nowe zdjęcie z aparatu pojawi się tu z chwilą sprzed i po nim.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 2)], spacing: 2) {
                ForEach(moving) { LiveTile(post: $0) }
            }
        }
    }

    /// The person: the name large on the left and the picture beside it, the description, and the counts as one quiet line,
    /// so that the pictures begin high on the page.
    private var header: some View {
        let authored = store.posts.filter { $0.author == person }
        let friends = store.people.filter { store.relation(to: $0) == .friend }.count
        let received = authored.reduce(0) { $0 + $1.likeCount }
        let bio = store.bio(person)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.name(person)).font(.title.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8)
                    Text(store.nick(person)).font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Avatar(person: person, size: 80)
            }
            if !bio.isEmpty {
                MentionText(bio).font(.subheadline).lineSpacing(2).foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if isOwn {
                NavigationLink { editor } label: {
                    Text("Dodaj opis profilu").font(.subheadline).foregroundStyle(Color.textSecondary)
                        .frame(minHeight: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { counts(authored.count, friends, received) }
                VStack(alignment: .leading, spacing: 4) { counts(authored.count, friends, received) }
            }
            if !isOwn {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { otherActions }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 10) { otherActions }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func counts(_ posts: Int, _ friends: Int, _ likes: Int) -> some View {
        metric("Posty", posts)
        if isOwn { metric("Znajomi", friends) }
        metric("Polubienia", likes)
    }

    private var editor: some View {
        ProfileEditor(name: store.name(person), handle: String(store.handle(person).dropFirst()),
                      bio: store.bio(person), avatarPostID: store.avatarPostID(person))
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

    private func tabBar(_ current: ProfileTab, canSeeFrames: Bool) -> some View {
        var items: [GlassTabs<ProfileTab>.Item] = [.init(value: .gallery, title: "Galeria")]
        if isOwn { items.append(.init(value: .saved, title: "Zapisane")) }
        if canSeeFrames { items.append(.init(value: .frames, title: "RAULS")) }
        return GlassTabs(items: items, selected: current, stretched: true) { tab = $0 }
            .padding(.horizontal, 16)
    }

    private func metric(_ label: String, _ count: Int) -> some View {
        HStack(spacing: 5) {
            Text(count, format: .number.notation(.compactName)).fontWeight(.semibold).monospacedDigit()
            Text(LocalizedStringKey(label)).foregroundStyle(Color.textSecondary)
        }
        .font(.subheadline).lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// The wall of Discover: pictures from edge to edge, and now and then one four times as large, on the left and on the
/// right by turns. A film opens on the whole screen, a photo as a post.
private struct Mosaic: View {
    @EnvironmentObject private var store: SocialStore
    let posts: [Post]
    let width: CGFloat
    private let gap: CGFloat = 2

    private struct Block: Identifiable {
        let id: Int
        let large: Post?
        let small: [Post]
    }

    private var columns: Int { max(3, Int((width / 190).rounded())) }

    /// By turns a large picture with two columns of small ones beside it, and a plain row.
    private var blocks: [Block] {
        var result: [Block] = []
        var rest = posts[...]
        while !rest.isEmpty {
            let beside = (columns - 2) * 2
            if result.count % 2 == 0, rest.count > beside {
                let large = rest.removeFirst()
                result.append(Block(id: result.count, large: large, small: Array(rest.prefix(beside))))
                rest = rest.dropFirst(beside)
            } else {
                result.append(Block(id: result.count, large: nil, small: Array(rest.prefix(columns))))
                rest = rest.dropFirst(columns)
            }
        }
        return result
    }

    var body: some View {
        let side = max(1, (width - gap * CGFloat(columns - 1)) / CGFloat(columns))
        let height = side * 1.25
        LazyVStack(alignment: .leading, spacing: gap) {
            ForEach(blocks) { block in
                if let large = block.large {
                    let big = tile(large, side * 2 + gap, height * 2 + gap)
                    let others = VStack(alignment: .leading, spacing: gap) {
                        row(block.small.prefix(columns - 2), side, height)
                        row(block.small.dropFirst(columns - 2), side, height)
                    }
                    HStack(alignment: .top, spacing: gap) {
                        if block.id % 4 == 0 { big; others } else { others; big }
                    }
                } else {
                    row(block.small[...], side, height)
                }
            }
        }
        .frame(width: width)
    }

    private func row(_ posts: ArraySlice<Post>, _ width: CGFloat, _ height: CGFloat) -> some View {
        HStack(spacing: gap) {
            ForEach(posts) { tile($0, width, height) }
        }
    }

    private func tile(_ post: Post, _ width: CGFloat, _ height: CGFloat) -> some View {
        NavigationLink(value: post.film == nil ? Route.card(post.id) : Route.films(post.id)) {
            Photo(url: store.preview(post), maxSide: 720)
                .frame(width: width, height: height)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    if let film = post.film { FilmMark(length: film.length).padding(6) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(post.caption.isEmpty ? "Post \(store.nick(post.author))" : "\(store.nick(post.author)): \(post.caption)")
    }
}

private struct PhotoGrid<Content: View>: View {
    @EnvironmentObject private var store: SocialStore
    let posts: [Post]
    var least: CGFloat = 112
    let cell: (Post, Photo) -> Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: least), spacing: 2)], spacing: 2) {
            ForEach(posts) { post in
                cell(post, Photo(url: store.preview(post), maxSide: 720))
                    .aspectRatio(4 / 5, contentMode: .fit)
                    .background(Color.surface)
                    .overlay(alignment: .topLeading) {
                        if let film = post.film { FilmMark(length: film.length).padding(5) }
                    }
                    .overlay(alignment: .topTrailing) {
                        if store.library.answer(to: post) != nil || store.library.root(of: post.id) != post.id {
                            Image(systemName: "person.2.fill").font(.caption2).foregroundStyle(.white)
                                .padding(6).shadow(color: .black.opacity(0.6), radius: 3)
                                .accessibilityLabel("Wspólny moment")
                        }
                    }
                    .clipped()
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
    /// The picture chosen now, already cropped (a square JPEG of 640 px and its look), or the one the profile has.
    @State private var pickerItem: PhotosPickerItem?
    @State private var pickedData: Data?
    @State private var pickedImage: UIImage?
    @State private var hasFile = false
    @State private var loadingPicture = false
    @State private var choosing = false
    @State private var choosingGallery = false
    @State private var choosingPost = false
    @State private var postChoice: String?
    @State private var cropping: CropItem?

    private var posts: [Post] { store.posts.filter { $0.author == store.viewer } }

    /// True when there is a picture to crop or to take away.
    private var hasPicture: Bool { pickedImage != nil || hasFile || avatarPostID != nil }

    init(name: String, handle: String, bio: String, avatarPostID: String?) {
        _name = State(initialValue: name)
        _handle = State(initialValue: handle)
        _bio = State(initialValue: bio)
        _avatarPostID = State(initialValue: avatarPostID)
    }

    /// Opens the cropping of a picture that has been read: from the gallery, from a post or the current one.
    private func startCropping(_ load: @escaping () async -> Data?) {
        loadingPicture = true
        error = nil
        Task {
            defer { loadingPicture = false }
            guard let raw = await load(),
                  let image = await Task.detached(operation: { AvatarImage.image(from: raw, maxSide: 2000) }).value else {
                error = String(localized: "Nie udało się wczytać tego zdjęcia.")
                return
            }
            cropping = CropItem(image: image)
        }
    }

    private func gallery(_ item: PhotosPickerItem?) {
        guard let item else { return }
        pickerItem = nil
        startCropping { try? await item.loadTransferable(type: Data.self) }
    }

    private func fromPost(_ id: String?) {
        guard let id, let post = posts.first(where: { $0.id == id }), let url = store.photo(post) else { return }
        postChoice = nil
        startCropping { try? await MediaLoader.data(url) }
    }

    private func cropCurrent() {
        if let pickedData { startCropping { pickedData }; return }
        guard let url = store.avatar(store.viewer) else { return }
        startCropping { try? await MediaLoader.data(url) }
    }

    private func removePicture() {
        avatarPostID = nil
        pickedData = nil
        pickedImage = nil
        hasFile = false
    }

    private func cropped(_ image: UIImage) {
        guard let jpeg = image.jpegData(compressionQuality: 0.85) else { return }
        pickedData = jpeg
        pickedImage = UIImage(data: jpeg)
        avatarPostID = nil
        hasFile = false
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                avatarHeader
                card {
                    field("Nazwa profilu") {
                        TextField("Imię i nazwisko", text: $name)
                            .textInputAutocapitalization(.words)
                    }
                    Rectangle().fill(Color.hairline).frame(height: 1)
                    field("Nazwa użytkownika") {
                        HStack(spacing: 2) {
                            Text("@").foregroundStyle(Color.textSecondary)
                            TextField("nazwa", text: $handle)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .disabled(store.handleUnlocks != nil)
                                .opacity(store.handleUnlocks != nil ? 0.55 : 1)
                        }
                    }
                    if let unlock = store.handleUnlocks {
                        Label("Nazwę użytkownika zmienisz raz na 30 dni. Następna zmiana: \(unlock.formatted(date: .long, time: .omitted)).",
                              systemImage: "lock")
                            .font(.caption).foregroundStyle(Color.textSecondary)
                    }
                }
                card {
                    field("O mnie") {
                        TextField("Napisz coś o sobie. Oznacz znajomych przez @.", text: $bio, axis: .vertical)
                            .lineLimit(3...6)
                    }
                    HStack {
                        Spacer()
                        Text("\(bio.count) / 160")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(bio.count > 160 ? Color.red : Color.textSecondary)
                    }
                    MentionSuggestions(text: $bio).padding(.horizontal, -14)
                }
                Text("Nazwę profilu możesz zmieniać w każdej chwili (do 50 znaków). Nazwę użytkownika zmienisz raz na 30 dni: użyj do 30 znaków, liter a–z, cyfr, kropek i podkreśleń.")
                    .font(.footnote).foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .disabled(saving)
        .navigationBarBackButtonHidden(saving)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.canvas.ignoresSafeArea())
        .centeredTitle("Edytuj profil")
        .tint(Color.brand)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving {
                    RaulsLoader().accessibilityLabel("Zapisywanie profilu")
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

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func field<Content: View>(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Color.textSecondary)
            content()
        }
    }

    /// One button for the picture: it asks where it comes from (the gallery or the person's own posts), and what is
    /// chosen is cropped in the circle before it is kept. The posts of RAULS keep their frames to themselves; the
    /// profile picture is only a main photo.
    private var avatarHeader: some View {
        VStack(spacing: 14) {
            Button { choosing = true } label: {
                Group {
                    if let pickedImage {
                        Image(uiImage: pickedImage).resizable().scaledToFill()
                            .frame(width: 112, height: 112).clipShape(Circle())
                    } else if hasFile, let url = store.avatar(store.viewer) {
                        Photo(url: url, maxSide: 320)
                            .frame(width: 112, height: 112)
                            .clipShape(Circle())
                    } else if let selected = posts.first(where: { $0.id == avatarPostID }) {
                        Photo(url: store.preview(selected), maxSide: 320)
                            .frame(width: 112, height: 112)
                            .clipShape(Circle())
                    } else {
                        Image(systemName: "person.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(Color.textSecondary)
                            .frame(width: 112, height: 112)
                            .background(Color.surface, in: Circle())
                    }
                }
                .overlay { Circle().strokeBorder(Color.ink.opacity(0.18), lineWidth: 2) }
                .overlay { if loadingPicture { RaulsLoader(size: 46, ink: .white, glass: true) } }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Color.brand, in: Circle())
                        .overlay { Circle().strokeBorder(Color.canvas, lineWidth: 3) }
                }
                .shadow(color: .black.opacity(0.35), radius: 14, y: 5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(hasPicture ? LocalizedStringKey("Zmień zdjęcie") : LocalizedStringKey("Dodaj zdjęcie"))
            Button { choosing = true } label: {
                Text(hasPicture ? LocalizedStringKey("Zmień zdjęcie") : LocalizedStringKey("Dodaj zdjęcie"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 14).frame(minHeight: 36)
                    .background(Color.surface, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .onAppear { hasFile = store.avatarFile(store.viewer) != nil && avatarPostID == nil }
        .confirmationDialog("Zdjęcie profilowe", isPresented: $choosing, titleVisibility: .visible) {
            Button("Z galerii") { choosingGallery = true }
            if !posts.isEmpty { Button("Z moich postów") { choosingPost = true } }
            if hasPicture { Button("Przytnij obecne") { cropCurrent() } }
            if hasPicture { Button("Usuń zdjęcie", role: .destructive) { removePicture() } }
            Button("Anuluj", role: .cancel) {}
        }
        .photosPicker(isPresented: $choosingGallery, selection: $pickerItem, matching: .images, photoLibrary: .shared())
        .onChange(of: pickerItem) { _, item in gallery(item) }
        .sheet(isPresented: $choosingPost) {
            NavigationStack { AvatarPicker(posts: posts, selection: $postChoice) }
        }
        .onChange(of: postChoice) { _, id in fromPost(id) }
        .fullScreenCover(item: $cropping) { item in
            AvatarCropView(image: item.image) { cropped($0) }
        }
    }

    private func save() {
        guard !saving else { return }
        let username = normalizedHandle(handle)
        if !validCloudHandle(username) {
            error = String(localized: "Użyj od 1 do 30 liter a–z, cyfr, kropek lub podkreśleń.")
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await store.updateProfile(name: name, handle: username, bio: bio, avatarPostID: avatarPostID,
                                              avatarUpload: pickedData, keepAvatarFile: hasFile && pickedData == nil)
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
        .background(Color.canvas.ignoresSafeArea())
        .centeredTitle("Wybierz zdjęcie")
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } } }
    }
}

/// Says that a small picture is a film, and how long it is.
private struct FilmMark: View {
    let length: Double

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "play.fill").font(.system(size: 8))
            Text(verbatim: Duration.seconds(max(1, length.rounded())).formatted(.time(pattern: .minuteSecond)))
                .monospacedDigit()
        }
        .font(.caption2.weight(.semibold)).foregroundStyle(.white)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(.black.opacity(0.5), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Film")
    }
}

/// A photo that moves when it is tapped or held, right where it stands.
private struct LiveTile: View {
    @EnvironmentObject private var store: SocialStore
    let post: Post
    @State private var playing = false
    /// As in the feed: every play has a player of its own.
    @State private var run = 0

    private func play() {
        guard !playing else { return }
        run += 1
        playing = true
    }

    var body: some View {
        Color.surface
            .aspectRatio(4 / 5, contentMode: .fit)
            .overlay { Photo(url: store.preview(post), maxSide: 720) }
            .overlay {
                if playing {
                    if let url = store.live(post) {
                        LivePlayer(source: .remote(url), film: store.filmFile(post).map { LivePlayer.Middle(url: $0, sound: false) }) { playing = false }.id(run)
                    } else {
                        MomentPlayer(frames: store.film(post), main: store.photo(post), fill: true) { playing = false }.id(run)
                    }
                }
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 7) {
                    Wordmark().frame(width: 34, height: 9)
                    if let day = post.published { Text(day.formatted(date: .abbreviated, time: .omitted)) }
                }
                .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                .padding(8)
                .shadow(color: .black.opacity(0.6), radius: 3)
                .opacity(playing ? 0 : 1)
            }
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { play() }
            .holdToPlay { play() } ended: { withAnimation(.easeOut(duration: 0.2)) { playing = false } }
            .accessibilityElement()
            .accessibilityLabel(post.caption.isEmpty ? String(localized: "Odtwórz moment") : post.caption)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { play() }
    }
}

