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
                PersonText(person: person, name: true).font(.subheadline.weight(.bold))
                Text(store.nick(person)).font(.footnote).foregroundStyle(Color.textSecondary)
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
    /// There are no older posts left for the wall.
    @State private var ended = false

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What is looked for in the tag search: the word typed (the mark and anything after a space are left out).
    private var tagKey: String? {
        guard scope == .tags else { return nil }
        let word = query.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        return word.filter { $0 != Tags.marker }.lowercased()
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
                    if scope == .tags { tagsContent }
                    if scope == .all, query.isEmpty {
                        chart
                        newcomers
                    }
                    if scope != .people, scope != .tags {
                        if !posts.isEmpty {
                            if !query.isEmpty { SectionTitle(title: "Posty") }
                            Mosaic(posts: posts, width: proxy.size.width).padding(.horizontal, -margin)
                            if query.isEmpty, !ended { LoadsMore { ended = await !store.older() } }
                        } else if scope == .posts {
                            empty("Brak postów", query.isEmpty ? "Gdy inni dodadzą zdjęcia, znajdziesz je tutaj." : "Nic nie pasuje do „\(query)”.")
                        }
                    }
                    if scope == .people || (scope == .all && (!query.isEmpty || posts.isEmpty)) {
                        if matches.isEmpty {
                            if scope == .people || posts.isEmpty {
                                empty("Brak osób", query.isEmpty ? "Gdy inne osoby dołączą, znajdziesz je tutaj." : "Nikt nie pasuje do „\(query)”.")
                            }
                        } else {
                            people(matches, relation: .incoming, title: "Zaproszenia")
                            people(matches, relation: .stranger, title: "Poznaj innych")
                            people(matches, relation: .friend, title: "Twoi znajomi")
                            people(matches, relation: .sent, title: "Wysłane zaproszenia")
                        }
                    }
                }
                .padding(.horizontal, margin)
                .padding(.top, 6).padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .hidingHeader(query.isEmpty ? String(localized: "Szukaj") : query) { searchBar(margin: margin) }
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
        .task { await store.fetchTopTrends() }
        // Somebody who is not on this phone yet is looked for on the server.
        .task(id: query) {
            guard scope != .tags, !query.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { await store.search(query) }
            // Left standing it was meant; the half words on the way to it are not.
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { store.searched(query) }
        }
        #if DEBUG
        .onAppear { if ScreenTour.screen == "tags" { scope = .tags } }
        #endif
    }

    private var topTrends: [Post] {
        #if DEBUG
        if ScreenTour.wall { return [] }
        #endif
        return Array(store.trends.prefix(5))
    }

    /// The trends with the most going on, as a chart: the place, the leader's picture, who began it and how many are in it.
    @ViewBuilder private var chart: some View {
        let trends = topTrends
        if !trends.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Na topie").font(.heading(20)).accessibilityAddTraits(.isHeader).padding(.bottom, 4)
                ForEach(Array(trends.enumerated()), id: \.element.id) { index, root in
                    let trend = store.trend(of: root.id)
                    let leader = trend.first ?? root
                    NavigationLink(value: Route.post(leader.id)) {
                        HStack(spacing: 14) {
                            Text(index + 1, format: .number).font(.heading(22)).monospacedDigit()
                                .foregroundStyle(index == 0 ? Color.brand : Color.textPrimary)
                                .frame(width: 34, alignment: .leading)
                            Photo(url: store.preview(leader), maxSide: 240)
                                .frame(width: 52, height: 65)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(root.caption.isEmpty ? store.nick(root.author) : Tags.title(root.caption))
                                    .font(.headline).lineLimit(2)
                                Text("Prowadzi \(store.nick(leader.author))").foregroundStyle(Color.textSecondary)
                                    .font(.footnote).lineLimit(1)
                                Text("Postów w trendzie: \(max(trend.count, root.trendCount ?? 0))").foregroundStyle(Color.textSecondary)
                                    .font(.footnote).lineLimit(1)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    if index < trends.count - 1 { Rectangle().fill(Color.hairline).frame(height: 1) }
                }
            }
        }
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
                                        if waiting.contains(person) { Avatar.shape(68).strokeBorder(Color.brand, lineWidth: 2) }
                                    }
                                PersonText(person: person).font(.caption).lineLimit(1).frame(width: 74)
                            }
                            .contentShape(Rectangle())
                            .shrinksAtEnds()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 92)
            }
            .scrollIndicators(.hidden)
            .modifier(ShrinkingRow())
            .scrollClipDisabled()
        }
    }

    /// The tag search: the tags from the most used down. Each has a page of its own.
    @ViewBuilder private var tagsContent: some View {
        if tagList.isEmpty {
            empty("Brak znaczników", query.isEmpty
                  ? "Gdy ktoś użyje znacznika, pojawi się tutaj."
                  : "Nic nie pasuje do „\(query)”.")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(tagList) { item in
                    TagRow(item: item)
                }
            }
        }
    }

    /// A fixed search field and scope pills: nothing slides, collapses or overlaps the content.
    /// Wide: the scope pills on the left and a small glass search field on the right, on one line. On a narrow
    /// screen the field takes its own line above the pills.
    private func searchBar(margin: CGFloat) -> some View {
        let pills = GlassTabs(items: DiscoverScope.allCases.filter { $0 != .tags }.map { .init(value: $0, title: $0.rawValue) },
                              selected: scope == .tags ? nil : scope) { scope = $0 }
            .leaves(2)
        // Beside the field, since it changes what is searched for: the T turns the words into a tag, and back.
        let tags = Button { scope = scope == .tags ? .all : .tags } label: { TagDot(lit: scope == .tags, size: 40) }
            .buttonStyle(.plain)
            .accessibilityLabel(LocalizedStringKey(DiscoverScope.tags.rawValue))
            .accessibilityAddTraits(scope == .tags ? .isSelected : [])
            .leaves(1)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                pills
                Spacer(minLength: 12)
                SearchField(text: $search, prompt: scope == .tags ? "Szukaj znacznika" : "Szukaj", tag: scope == .tags, height: 40).frame(width: 230).leaves(0)
                tags
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    SearchField(text: $search, prompt: scope == .tags ? "Szukaj znacznika" : "Szukaj osób i postów",
                                tag: scope == .tags, height: 40).leaves(0)
                    tags
                }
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

/// Everything that uses a tag, the newest first.
struct TagPage: View {
    @EnvironmentObject private var store: SocialStore
    let tag: String

    private var posts: [Post] {
        store.posts.filter { post in
            // The whole word: the page of "kot" is not the place for "kotlet".
            Tags.tags(in: post.caption).contains(tag) || post.comments.contains { Tags.tags(in: $0.text).contains(tag) }
        }
        .sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
    }

    var body: some View {
        let posts = self.posts
        GeometryReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    TagHeader(tag: tag).padding(.horizontal, FeedLayout.margin(forWidth: proxy.size.width))
                    if posts.isEmpty {
                        ContentUnavailableView("Brak postów", systemImage: "magnifyingglass",
                                               description: Text("Nikt jeszcze nie użył tego znacznika."))
                            .frame(maxWidth: .infinity)
                    } else {
                        Mosaic(posts: posts, width: proxy.size.width)
                        if store.hasOlderPosts(tagged: tag) { LoadsMore { await store.olderPosts(tagged: tag) } }
                    }
                }
                .padding(.top, 6).padding(.bottom, 20)
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .centeredTitle(verbatim: String(localized: "Znacznik"), further: tag)
        .task {
            store.searched(tag)
            await store.fetchPosts(tagged: tag)
        }
    }
}

private struct SectionTitle: View {
    let title: String

    var body: some View {
        Text(LocalizedStringKey(title)).font(.heading(17))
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
    /// On a profile the buttons share the whole width.
    var stretched = false

    var body: some View {
        Group {
            switch store.relation(to: person) {
            case .stranger where !store.acceptsInvites(person):
                Text("Zaproszenia wyłączone")
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                    .frame(minHeight: 44)
            case .stranger:
                Button("Zaproś") { store.setRelation(.sent, to: person) }
                    .buttonStyle(PrimaryButton(stretched: stretched))
                    .accessibilityLabel("Zaproś do znajomych")
            case .sent:
                Button("Wysłano") { store.setRelation(.stranger, to: person) }
                    .buttonStyle(SoftButton(stretched: stretched))
                    .accessibilityLabel("Cofnij zaproszenie")
            case .incoming:
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Button("Akceptuj") { store.setRelation(.friend, to: person) }
                        .buttonStyle(PrimaryButton(stretched: stretched))
                    Button("Odrzuć") { store.setRelation(.stranger, to: person) }
                        .buttonStyle(SoftButton(stretched: stretched))
                }
            case .friend:
                friendMenu
            }
        }
        .font(.subheadline.weight(.semibold))
    }

    private var friendMenu: some View {
        Button { removing = true } label: {
            HStack(spacing: 6) {
                Text("Znajomi")
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.textSecondary)
            }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .frame(maxWidth: stretched ? .infinity : nil, minHeight: 44)
                .foregroundStyle(Color.primary)
                .background(Color.ink.opacity(0.12), in: Tile())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Usuń ze znajomych")
        .choice("Usunąć \(store.nick(person)) ze znajomych?",
                message: "Znikniecie z listy swoich znajomych. Możecie zaprosić się ponownie.", isPresented: $removing) {
            Choice("Usuń ze znajomych", nil, .destructive) { store.setRelation(.stranger, to: person) }
        }
    }
}

private enum ProfileTab: Hashable { case gallery, saved }

private enum OwnPage: Hashable { case settings, notifications, editor }

/// The buttons of one's own page. When the island leaves no room for all of them, the rest goes behind three dots; the bell
/// stays where it was.
private struct OwnTiles: View {
    @Environment(\.railRoom) private var room
    @ObservedObject var notifications: Notifications
    let open: (OwnPage) -> Void

    var body: some View {
        if room >= 3 {
            Button { open(.settings) } label: { Image(systemName: "gearshape") }.accessibilityLabel("Ustawienia")
        }
        if room >= 2 {
            Button { open(.notifications) } label: { counted("bell") }.accessibilityLabel(bell)
        }
        if room >= 3 {
            Button { open(.editor) } label: { Image(systemName: "pencil") }.accessibilityLabel("Edytuj profil")
        } else {
            ChoiceMenu {
                Choice("Ustawienia", "gearshape") { open(.settings) }
                if room < 2 { Choice("Powiadomienia", "bell") { open(.notifications) } }
                Choice("Edytuj profil", "pencil") { open(.editor) }
            } label: {
                if room < 2 { counted("ellipsis") } else { Image(systemName: "ellipsis") }
            }
            .accessibilityLabel("Więcej")
        }
    }

    private var bell: LocalizedStringKey {
        notifications.unreadCount > 0 ? "Powiadomienia, nowe: \(notifications.unreadCount)" : "Powiadomienia"
    }

    private func counted(_ symbol: String) -> some View {
        Image(systemName: symbol).overlay(alignment: .topTrailing) {
            let count = notifications.unreadCount
            if count > 0 {
                Text(min(count, 99), format: .number).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.white).fixedSize()
                    .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
                    .background(Color.brand, in: Tile())
                    .offset(x: 10, y: -9)
            }
        }
    }
}

struct ProfileView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var tab = ProfileTab.gallery
    /// The friends of somebody else, when they are shown to the viewer.
    @State private var circle: [Person]?
    /// How many posts there are, also those that have not been loaded.
    @State private var total = 0
    /// Opened from the buttons at the side.
    @State private var page: OwnPage?
    @Environment(\.openURL) private var openURL
    let person: Person

    private var isOwn: Bool { person == store.viewer }
    /// Further down, where their name has gone from the page, somebody else's page is named after them.
    private var pageName: String { isOwn ? String(localized: "Profil") : store.nick(person) }

    init(person: Person) {
        self.person = person
    }

    var body: some View {
        let posts = store.posts.filter { $0.author == person }
        GeometryReader { proxy in
            let wide = proxy.size.width >= 720 && !typeSize.isAccessibilitySize
            if wide {
                // Unfolded: two flat segments with a hairline between them. The person on the left; the pictures
                // and the saved posts on the right.
                let left = min(360, proxy.size.width * 0.34)
                TwoSegments(leftWidth: left) {
                    ScrollView { header(wide: true).padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 24) }
                        .scrollBounceBehavior(.basedOnSize).modifier(SoftTop())
                } right: {
                    ScrollView { gallery(posts, wall: proxy.size.width - left - 1, wide: true).padding(.top, 10).padding(.bottom, 20) }
                        .modifier(NamedTop(name: pageName))
                }
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        header(wide: false).padding(.horizontal, 16)
                        // The width of the page without the menu. A scroll view counts what lies under the menu too.
                        gallery(posts, wall: proxy.size.width)
                    }
                    .padding(.top, 8).padding(.bottom, 16)
                }
                .centeredTitle(verbatim: String(localized: "Profil"), further: isOwn ? nil : pageName)
                .environment(\.pageFace, isOwn ? nil : person)
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Color.brand)
        // Becoming a friend can open the list, and ending it can close it.
        .task(id: store.relation(to: person)) { if !isOwn { circle = await store.friends(of: person) } }
        .task { await store.fetchPosts(of: person) }
        .task { total = await store.postCount(of: person) ?? total }
        .task(id: tab) { if isOwn, tab == .saved { await store.fetchSaved() } }
        .navigationDestination(item: $page) { page in
            switch page {
            case .settings: SettingsView()
            case .notifications: NotificationsView()
            case .editor: editor
            }
        }
        .rail {
            if isOwn {
                OwnTiles(notifications: store.notifications) { next in
                    // A page of its own on the way: from the settings it goes on to posts.
                    if next == .settings, let settings = URL(string: "trendy-text://settings") { openURL(settings) } else { page = next }
                }
            } else {
                ChoiceMenu {
                    Choice("Udostępnij profil", "square.and.arrow.up") { shareProfile() }
                    if store.relation(to: person) == .friend {
                        if store.isFavourite(person) {
                            Choice("Usuń z ulubionych", "star.slash") { store.setFavourite(person, false) }
                        } else {
                            Choice("Dodaj do ulubionych", "star") { store.setFavourite(person, true) }
                        }
                        Choice("Usuń ze znajomych", "person.badge.minus", .destructive) { parting = true }
                    }
                    if store.isBlocked(person) {
                        Choice("Odblokuj \(store.nick(person))", "hand.raised.slash") { setBlocked(false) }
                    } else {
                        Choice("Zablokuj \(store.nick(person))", "hand.raised", .destructive) { blocking = true }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Więcej")
            }
        }
        .choice("Usunąć \(store.nick(person)) ze znajomych?",
                message: "Znikniecie z listy swoich znajomych. Możecie zaprosić się ponownie.", isPresented: $parting) {
            Choice("Usuń ze znajomych", nil, .destructive) { store.setRelation(.stranger, to: person) }
        }
        .choice("Zablokować \(store.nick(person))?",
                message: "Ta osoba nie wyśle Ci zaproszenia ani wiadomości, a jej posty znikną z Twojego feedu. Znajomość zostanie zakończona.",
                isPresented: $blocking) {
            Choice("Zablokuj", nil, .destructive) { setBlocked(true) }
        }
    }

    private func shareProfile() {
        ShareSheet.show(AppLink.person(String(store.handle(person).dropFirst())).url)
    }

    private func setBlocked(_ value: Bool) {
        Task {
            do { try await store.setBlocked(person, value) }
            catch { store.problem = error.localizedDescription }
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var blocking = false
    @State private var parting = false

    @ViewBuilder private func gallery(_ posts: [Post], wall: CGFloat, wide: Bool = false) -> some View {
        let current: ProfileTab = isOwn ? tab : .gallery
        let shown = current == .saved ? store.posts.filter { $0.saved(by: store.viewer) } : posts
        VStack(alignment: .leading, spacing: 12) {
            if isOwn { tabBar(current) }
            if store.isClosed(person) {
                VStack(spacing: 10) {
                    Image(systemName: "lock.fill").font(.system(size: 26, weight: .semibold))
                        .frame(width: 66, height: 66)
                        .background(Color.ink.opacity(0.1), in: Circle())
                        .accessibilityHidden(true)
                    Text("To konto jest prywatne").font(.headline)
                    Text("Posty widzą tylko znajomi. Wyślij zaproszenie, aby je zobaczyć.")
                        .font(.subheadline).foregroundStyle(Color.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40).padding(.horizontal, 24)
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
            } else if current == .gallery {
                // The same wall as in Discover: the newest one stands out.
                Mosaic(posts: shown, width: wall)
                if store.hasOlderPosts(of: person) { LoadsMore { await store.olderPosts(of: person) } }
            } else {
                PhotoGrid(posts: shown, least: wide ? 150 : 112) { post, thumbnail in
                    NavigationLink(value: Route.post(post.id)) { thumbnail }
                        .accessibilityLabel(post.caption.isEmpty ? String(localized: "Otwórz zdjęcie") : post.caption)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The person: folded, the name with the picture beside it; unfolded, one under the other in the narrow part. The
    /// counts are small, and what somebody has won hangs on their picture.
    private func header(wide: Bool) -> some View {
        let authored = store.posts.filter { $0.author == person }
        let friends = isOwn ? store.friends : circle
        let mutual = isOwn ? [] : (circle ?? []).filter { store.relation(to: $0) == .friend }
        // Trends are what a person is known for here: those that began with their post, and those they lead.
        let started = authored.filter { store.trend(of: $0.id).count > 1 && store.library.root(of: $0.id) == $0.id }.count
        let leading = authored.filter { let trend = store.trend(of: $0.id); return trend.count > 1 && trend[0].id == $0.id }.count
        let closed = store.isClosed(person)
        return VStack(alignment: .leading, spacing: 14) {
            if wide {
                HStack(alignment: .bottom, spacing: 12) {
                    portrait(leading, size: 112)
                    Spacer(minLength: 0)
                    if isOwn { shareButton }
                }
                names(wide: true)
            } else {
                HStack(alignment: .center, spacing: 16) {
                    names(wide: false)
                    portrait(leading, size: 92)
                }
            }
            about
            HStack(alignment: .center, spacing: 12) {
                if !closed || friends != nil {
                    // Along one line, or below one another where it is narrow.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 18) { counts(authored, started, friends, closed) }.fixedSize()
                        HStack(spacing: 11) { counts(authored, started, friends, closed) }.fixedSize()
                        VStack(alignment: .leading, spacing: 4) { counts(authored, started, friends, closed) }
                    }
                }
                if isOwn, !wide {
                    Spacer(minLength: 0)
                    shareButton
                }
            }
            if !mutual.isEmpty {
                NavigationLink(value: Route.friends(person)) {
                    HStack(spacing: 8) {
                        HStack(spacing: -8) {
                            ForEach(mutual.prefix(3)) { friend in
                                Avatar(person: friend, size: 26).overlay { Circle().strokeBorder(Color.canvas, lineWidth: 2) }
                            }
                        }
                        .accessibilityHidden(true)
                        Text(mutual.count == 1 ? LocalizedStringKey("Znasz też: \(store.nick(mutual[0]))") : LocalizedStringKey("Wspólni znajomi: \(mutual.count)"))
                            .font(.footnote.weight(.medium)).foregroundStyle(Color.textSecondary).lineLimit(1)
                    }
                    .frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !isOwn {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { otherActions }
                    VStack(alignment: .leading, spacing: 10) { otherActions }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var shareButton: some View {
        Button { shareProfile() } label: {
            Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .semibold)).offset(y: -1)
                .foregroundStyle(Color.textPrimary)
                .frame(width: 40, height: 40).background(Color.ink.opacity(0.1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(RailPress())
        .accessibilityLabel("Udostępnij profil")
    }

    private func names(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            PersonText(person: person, name: true).font(.heading(wide ? 22 : 20)).lineLimit(2).minimumScaleFactor(0.7)
            HStack(spacing: 5) {
                Text(store.nick(person))
                if store.hasPrivateAccount(person) {
                    Image(systemName: "lock.fill").imageScale(.small).accessibilityLabel("Konto prywatne")
                }
            }
            .font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What people say about themselves, across the whole width under the name and the picture.
    @ViewBuilder private var about: some View {
        let bio = store.bio(person).trimmingCharacters(in: .whitespacesAndNewlines)
        if !bio.isEmpty {
            MentionText(bio).font(.subheadline).lineSpacing(2).foregroundStyle(Color.textPrimary)
                .lineLimit(8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if isOwn {
            NavigationLink { editor } label: {
                Text("Dodaj opis profilu").font(.subheadline).foregroundStyle(Color.textSecondary)
                    .frame(minHeight: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// The picture, and on it how many trends the person leads.
    private func portrait(_ leading: Int, size: CGFloat) -> some View {
        DropAvatar(person: person, size: size)
            .overlay(alignment: .bottom) {
                if leading > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "trophy.fill").font(.system(size: 10, weight: .semibold))
                        Text(leading, format: .number.notation(.compactName)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9).frame(height: 24)
                    .background(Color.brand, in: Capsule())
                    .overlay { Capsule().inset(by: -1.5).stroke(Color.canvas, lineWidth: 3) }
                    .offset(y: 9)
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("1. miejsca")
                    .accessibilityValue("\(leading)")
                }
            }
    }

    /// The counts of a closed account would all say nothing; who its friends are may still be shown.
    @ViewBuilder private func counts(_ authored: [Post], _ started: Int, _ friends: [Person]?, _ closed: Bool) -> some View {
        if !closed {
            let posts = max(total, authored.count)
            metric(String(localized: "Liczba postów \(posts)"), posts)
            metric(String(localized: "Liczba trendów \(started)"), started)
        }
        if let friends {
            NavigationLink(value: Route.friends(person)) { metric(String(localized: "Liczba znajomych \(friends.count)"), friends.count).contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }
    }

    private var editor: some View {
        ProfileEditor(name: store.name(person), bio: store.bio(person), avatarPostID: store.avatarPostID(person))
    }

    @ViewBuilder private var otherActions: some View {
        RelationshipControls(person: person, stretched: true)
        if store.canMessage(person) || store.messaging.thread(with: person) != nil {
            NavigationLink(value: Route.chat(person)) {
                Label("Napisz", systemImage: "bubble.left")
            }
            .buttonStyle(SoftButton(stretched: true))
        }
    }

    private func tabBar(_ current: ProfileTab) -> some View {
        GlassTabs(items: [.init(value: .gallery, title: "Galeria"), .init(value: .saved, title: "Zapisane")], selected: current, stretched: true) { tab = $0 }
            .padding(.horizontal, 16)
    }

    /// The label comes in the form its number asks for: 1 post, 2 posty, 5 postów. A plural in the catalogue has to hold
    /// the number itself, so it stands before a bar and only the word after it is shown.
    private func metric(_ label: String, _ count: Int) -> some View {
        HStack(spacing: 5) {
            Text(count, format: .number.notation(.compactName)).fontWeight(.bold).monospacedDigit().foregroundStyle(Color.textPrimary)
            Text(verbatim: label.components(separatedBy: "|").last ?? label).foregroundStyle(Color.textSecondary)
        }
        .font(.subheadline).lineLimit(1)
        .frame(minHeight: 30)
        .accessibilityElement(children: .combine)
    }
}

/// The wall of Discover: pictures from edge to edge, and now and then one four times as large, on the left and on the
/// right by turns.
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
        NavigationLink(value: Route.post(post.id)) {
            Photo(url: store.preview(post), maxSide: 720)
                .frame(width: width, height: height)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    PlaceMark(trend: store.trend(of: post.id), id: post.id)
                }
                .overlay(alignment: .topLeading) {
                    if let film = post.film { FilmMark(length: film.length).padding(6) }
                }
                .contentShape(Rectangle())
                .modifier(TintsName(id: post.id, url: store.preview(post)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(post.caption.isEmpty ? "Post \(store.nick(post.author))" : "\(store.nick(post.author)): \(post.caption)")
    }
}

struct PhotoGrid<Content: View>: View {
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
                        if let film = post.film { FilmMark(length: film.length).padding(6) }
                    }
                    .overlay(alignment: .topTrailing) {
                        PlaceMark(trend: store.trend(of: post.id), id: post.id)
                    }
                    .modifier(TintsName(id: post.id, url: store.preview(post)))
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
    @State private var choosingGallery = false
    @State private var choosingPost = false
    @State private var postChoice: String?
    @State private var cropping: CropItem?

    private var posts: [Post] { store.posts.filter { $0.author == store.viewer } }

    /// True when there is a picture to crop or to take away.
    private var hasPicture: Bool { pickedImage != nil || hasFile || avatarPostID != nil }

    init(name: String, bio: String, avatarPostID: String?) {
        _name = State(initialValue: name)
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
            VStack(alignment: .leading, spacing: 0) {
                // As on the profile itself: the name large at the left, the picture beside it.
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        caption("Nazwa wyświetlana")
                        TextField("Imię i nazwisko", text: $name, prompt: Text("Imię i nazwisko").foregroundStyle(Color.textHint))
                            .font(.heading(20))
                            .textInputAutocapitalization(.words)
                            .frame(minHeight: 40)
                            .disabled(store.verified(store.viewer) == "yes")
                        Text(store.nick(store.viewer)).font(.subheadline).foregroundStyle(Color.textSecondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    picture
                }
                .padding(.bottom, 20)
                line
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        caption("O mnie")
                        Spacer()
                        Text(verbatim: "\(Bio.size(bio)) / \(Bio.most)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Bio.size(bio) >= Bio.most ? Color.brand : Color.textSecondary)
                    }
                    TextField("Napisz coś o sobie. Oznacz znajomych przez @.", text: $bio, prompt: Text("Napisz coś o sobie. Oznacz znajomych przez @.").foregroundStyle(Color.textHint), axis: .vertical)
                        .font(.body).lineSpacing(2)
                        .lineLimit(3...8)
                        .onChange(of: bio) { _, now in let fits = Bio.fitted(now); if fits != now { bio = fits } }
                    MentionSuggestions(text: $bio).padding(.horizontal, -14)
                }
                .padding(.vertical, 18)
                line
                Text(store.verified(store.viewer) == "yes" ? "Twoje konto jest zweryfikowane. Żeby zmienić nazwę lub nick, napisz do wsparcia." : "Nick zmienisz w Ustawienia → Konto.")
                    .font(.footnote).foregroundStyle(Color.textSecondary)
                    .padding(.top, 14)
            }
            .padding(.horizontal, 16).padding(.vertical, 20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .disabled(saving)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.canvas.ignoresSafeArea())
        .centeredTitle("Edytuj profil")
        .tint(Color.brand)
        .rail {
            if saving {
                RailBusy().accessibilityLabel("Zapisywanie profilu")
            } else {
                Button(action: save) { RailLabel("Zapisz", "checkmark") }
            }
        }
        .backTile(hidden: saving)
        .notice("Nie udało się zapisać profilu", $error)
    }

    private func caption(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(Color.textSecondary)
    }

    private var line: some View { Rectangle().fill(Color.hairline).frame(height: 1) }

    /// One button for the picture: it asks where it comes from (the gallery or the person's own posts), and what is
    /// chosen is cropped before it is kept.
    private var picture: some View {
        Group {
            ChoiceMenu {
                Choice("Z galerii", "photo.on.rectangle") { choosingGallery = true }
                if !posts.isEmpty { Choice("Z moich postów", "square.grid.2x2") { choosingPost = true } }
                if hasPicture {
                    Choice("Przytnij obecne", "crop") { cropCurrent() }
                    Choice("Usuń zdjęcie", "trash", .destructive) { removePicture() }
                }
            } label: {
                Group {
                    if let pickedImage {
                        Image(uiImage: pickedImage).resizable().scaledToFill()
                            .frame(width: 112, height: 112).clipShape(Avatar.shape(112))
                    } else if hasFile, let url = store.avatar(store.viewer) {
                        Photo(url: url, maxSide: 320)
                            .frame(width: 112, height: 112)
                            .clipShape(Avatar.shape(112))
                    } else if let selected = posts.first(where: { $0.id == avatarPostID }) {
                        Photo(url: store.preview(selected), maxSide: 320)
                            .frame(width: 112, height: 112)
                            .clipShape(Avatar.shape(112))
                    } else {
                        Image(systemName: "person.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(Color.textSecondary)
                            .frame(width: 112, height: 112)
                            .background(Color.surface, in: Avatar.shape(112))
                    }
                }
                .overlay { if loadingPicture { TrendyLoader(size: 46, ink: .white, glass: true) } }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.brand, in: Tile())
                        .padding(6)
                }
            }
            .buttonStyle(RailPress())
            .accessibilityLabel(hasPicture ? LocalizedStringKey("Zmień zdjęcie") : LocalizedStringKey("Dodaj zdjęcie"))
        }
        .onAppear { hasFile = store.avatarFile(store.viewer) != nil && avatarPostID == nil }
        .photosPicker(isPresented: $choosingGallery, selection: $pickerItem, matching: .images, photoLibrary: .shared())
        .onChange(of: pickerItem) { _, item in gallery(item) }
        .fullScreenCover(isPresented: $choosingPost) {
            NavigationStack { AvatarPicker(posts: posts, selection: $postChoice) }
        }
        .onChange(of: postChoice) { _, id in fromPost(id) }
        .fullScreenCover(item: $cropping) { item in
            AvatarCropView(image: item.image) { cropped($0) }
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await store.updateProfile(name: name, handle: String(store.handle(store.viewer).dropFirst()), bio: bio,
                                              avatarPostID: avatarPostID,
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
        .rail {
            Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Anuluj")
        }
    }
}

/// The place a post holds in its trend, on a small picture. The first place stands out.
private struct PlaceMark: View {
    let trend: [Post]
    let id: String

    var body: some View {
        if trend.count > 1, let index = trend.firstIndex(where: { $0.id == id }) {
            Text(index + 1, format: .number).font(.heading(12)).monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 24, minHeight: 24)
                // In a shape: a colour alone would run on to the edge of the screen from a picture that lies at the end.
                .background(index == 0 ? Color.brand : Color.black.opacity(0.5), in: Tile())
                .padding(6)
                .accessibilityLabel("Miejsce \(index + 1) z \(trend.count)")
        }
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
        .padding(.horizontal, 7).frame(height: 24)
        .background(.black.opacity(0.5), in: Tile())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Film")
    }
}
