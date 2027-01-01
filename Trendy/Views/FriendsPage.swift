import SwiftUI

/// The friends of a person: those the viewer knows as well come first.
struct FriendsPage: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    @State private var friends: [Person]?
    @State private var asked = false
    @State private var search = ""
    /// Favourites stand first, as they were when the page was opened: nobody moves away under the finger.
    @State private var first: Set<Person> = []

    private var shown: [Person] {
        let word = search.trimmingCharacters(in: .whitespaces).lowercased()
        // One's own list follows every change by itself.
        let all = person == store.viewer ? store.friends : friends ?? []
        guard !word.isEmpty else { return all }
        return all.filter { store.nick($0).lowercased().contains(word) || store.name($0).lowercased().contains(word) }
    }

    var body: some View {
        let own = person == store.viewer
        let mutual = own ? [] : shown.filter { store.relation(to: $0) == .friend }
        let stars = own ? shown.filter { first.contains($0) } : []
        let rest = own ? shown.filter { !first.contains($0) } : shown.filter { store.relation(to: $0) != .friend }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.textSecondary)
                    TextField("Szukaj znajomych", text: $search, prompt: Text("Szukaj znajomych").foregroundStyle(Color.textHint))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                .font(.subheadline)
                .padding(.horizontal, 16).frame(height: 44)
                .background(Color.surface, in: Tile())
                .padding(.bottom, 10)
                if own, !store.friends.isEmpty {
                    Text("Dropy dla ulubionych zobaczą tylko znajomi z gwiazdką.")
                        .font(.footnote).foregroundStyle(Color.textSecondary).padding(.bottom, 4)
                }
                if !stars.isEmpty {
                    heading("Ulubieni")
                    ForEach(stars) { row($0) }
                    if !rest.isEmpty { heading("Pozostali") }
                }
                if !mutual.isEmpty {
                    heading("Wspólni znajomi")
                    ForEach(mutual) { row($0) }
                    if !rest.isEmpty { heading("Pozostali") }
                }
                ForEach(rest) { row($0) }
                if shown.isEmpty, own || asked {
                    Text(search.isEmpty ? LocalizedStringKey("Brak znajomych") : LocalizedStringKey("Nikogo nie znaleziono"))
                        .font(.subheadline).foregroundStyle(Color.textSecondary)
                        .frame(maxWidth: .infinity).padding(.top, 50)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: 640).frame(maxWidth: .infinity)
        }
        .overlay { if !own, !asked { TrendyLoader(size: 46, glass: true) } }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.canvas.ignoresSafeArea())
        .centeredTitle("Znajomi")
        .onAppear { first = Set(store.favourites) }
        .task {
            guard !own else { return }
            friends = await store.friends(of: person)
            asked = true
        }
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Color.textSecondary)
            .padding(.top, 10).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ friend: Person) -> some View {
        HStack(spacing: 0) {
            link(friend)
            if person == store.viewer { StarButton(person: friend) }
        }
    }

    private func link(_ friend: Person) -> some View {
        NavigationLink(value: Route.profile(friend)) {
            HStack(spacing: 12) {
                Avatar(person: friend, size: 46)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        PersonText(person: friend).font(.subheadline.weight(.bold)).foregroundStyle(Color.textPrimary)
                        if store.hasPrivateAccount(friend) {
                            Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Color.textSecondary)
                                .accessibilityLabel("Konto prywatne")
                        }
                    }
                    Text(store.name(friend)).font(.footnote).foregroundStyle(Color.textSecondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Puts a friend among the favourites and takes them out again.
private struct StarButton: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person

    var body: some View {
        let on = store.isFavourite(person)
        Button { store.setFavourite(person, !on) } label: {
            Image(systemName: on ? "star.fill" : "star").font(.system(size: 19, weight: .medium))
                .foregroundStyle(on ? Color.favourite : Color.textSecondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.2), value: on)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(on ? "Usuń z ulubionych" : "Dodaj do ulubionych")
        .accessibilityValue(Text(verbatim: store.nick(person)))
    }
}

/// Picks out the favourites before the first Drop for them goes out.
struct FavouritesWindow: View {
    @ObservedObject private var clock = ClockColumn.shared
    @EnvironmentObject private var store: SocialStore
    /// True when the Drop is to go out.
    let close: (Bool) -> Void

    var body: some View {
        VStack(spacing: 6) {
            SheetHead(title: Text("Wybierz ulubionych"), symbol: "xmark", label: "Zamknij") { close(false) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(store.friends) { friend in
                        HStack(spacing: 12) {
                            Avatar(person: friend, size: 42)
                            VStack(alignment: .leading, spacing: 1) {
                                PersonText(person: friend).font(.subheadline.weight(.bold)).foregroundStyle(Color.textPrimary)
                                Text(store.name(friend)).font(.footnote).foregroundStyle(Color.textSecondary)
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                            StarButton(person: friend)
                        }
                        .padding(.vertical, 4)
                    }
                    if store.friends.isEmpty {
                        Text("Brak znajomych").font(.subheadline).foregroundStyle(Color.textSecondary)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(.horizontal, 16)
            }
            Button("Wrzuć Dropa") { close(true) }.buttonStyle(PrimaryButton(stretched: true))
                .disabled(store.favourites.isEmpty)
                .padding(.horizontal, 16).padding(.bottom, 10)
        }
        .foregroundStyle(Color.textPrimary)
        .sheetHeights([OptionSheet.tall])
    }
}
