import SwiftUI

/// The friends of a person: those the viewer knows as well come first.
struct FriendsPage: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    @State private var friends: [Person]?
    @State private var asked = false
    @State private var search = ""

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
        let rest = own ? shown : shown.filter { store.relation(to: $0) != .friend }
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
