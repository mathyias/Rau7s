import SwiftUI

struct SocialView: View {
    @Environment(\.dismiss) private var dismiss
    let person: Person?
    let select: (Post) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if let person {
                    Profile(person: person, select: select)
                } else {
                    Friends(select: select)
                }
            }
            .navigationTitle(person == nil ? "Znajomi" : "Profil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gotowe") { dismiss() }
                }
            }
        }
    }
}

private struct Friends: View {
    let select: (Post) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Po zaakceptowaniu zaproszenia znajomy może zobaczyć klisze RAULS przy Twoich zdjęciach.")
                    .foregroundStyle(.secondary).font(.subheadline)
                ForEach(Person.allCases.filter { $0 != .me }) { person in
                    HStack {
                        NavigationLink {
                            Profile(person: person, select: select)
                                .navigationTitle("Profil")
                        } label: {
                            HStack {
                                Avatar(person: person)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(person.name).font(.headline)
                                    Text(person.handle).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Relationship(person: person)
                    }
                    Divider()
                }
                Text("To konta przykładowe. Zaproszenia są zapisywane lokalnie. Przełącznik na zdjęciach zmienia tylko podgląd.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .background(Color.ink)
    }
}

private struct Relationship: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    @State private var confirming = false

    var body: some View {
        Group {
            switch store.library.relation(to: person) {
            case .stranger:
                Button("Zaproś") { store.setRelation(.sent, to: person) }
                    .buttonStyle(.bordered)
            case .incoming:
                Button("Akceptuj") { store.setRelation(.friend, to: person) }
                    .buttonStyle(.borderedProminent).foregroundStyle(Color.ink)
            case .sent:
                Button("Cofnij zaproszenie") { store.setRelation(.stranger, to: person) }
                    .buttonStyle(.bordered)
            case .friend:
                Button { confirming = true } label: {
                    Label("Znajomi", systemImage: "checkmark")
                }
                .buttonStyle(.bordered)
                .confirmationDialog("Usunąć z grona znajomych?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Usuń", role: .destructive) { store.setRelation(.stranger, to: person) }
                    Button("Anuluj", role: .cancel) {}
                }
            }
        }
        .font(.subheadline.weight(.semibold))
        .buttonBorderShape(.capsule)
    }
}

private struct Profile: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    let select: (Post) -> Void

    var body: some View {
        let posts = store.posts.filter { $0.author == person }
        ScrollView {
            VStack(spacing: 12) {
                Avatar(person: person, size: 78)
                Text(person.name).font(.system(.title2, design: .rounded, weight: .bold))
                Text(person.handle).font(.system(.subheadline, design: .monospaced))
                    .foregroundStyle(.secondary)
                if person != .me {
                    Relationship(person: person)
                } else {
                    Label("Wersja testowa • dane na tym urządzeniu", systemImage: "iphone")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Divider().padding(.vertical, 8)
                if posts.isEmpty {
                    ContentUnavailableView("Brak zdjęć", systemImage: "camera",
                                           description: Text("Zrób zdjęcie w aparacie RAU7S i opublikuj je tutaj."))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], spacing: 8) {
                        ForEach(posts) { post in
                            Button { select(post) } label: {
                                Photo(url: store.photo(post), maxSide: 560)
                                    .aspectRatio(4/5, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(post.caption.isEmpty ? "Otwórz zdjęcie" : post.caption)
                        }
                    }
                }
            }.padding(16)
        }
        .background(Color.ink)
    }
}

struct CommentsView: View {
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    let postID: String

    var body: some View {
        if let post = store.posts.first(where: { $0.id == postID }) {
            VStack(spacing: 0) {
                HStack {
                    Text("Komentarze · \(post.comments.count)").font(.headline)
                    Spacer()
                    Button("Gotowe") { dismiss() }
                }.padding()
                Divider()
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            if !post.caption.isEmpty {
                                row(post.author, text: post.caption)
                                Divider()
                            }
                            if post.comments.isEmpty {
                                Text("Dodaj pierwszy komentarz").foregroundStyle(.secondary)
                            }
                            ForEach(post.comments) { item in
                                row(item.author, text: item.text).id(item.id)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: post.comments.count) { _, _ in
                        if let last = post.comments.last { reader.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                HStack {
                    TextField("Twój komentarz…", text: $draft, axis: .vertical)
                        .lineLimit(1...4).padding(12)
                        .background(Color.panel, in: RoundedRectangle(cornerRadius: 18))
                    Button {
                        if store.update({ $0.comment(draft, on: postID) }) { draft = "" }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.largeTitle).frame(width: 44, height: 44)
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Wyślij")
                }
                .padding()
            }
            .background(Color.ink)
        }
    }

    private func row(_ person: Person, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Avatar(person: person, size: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(person.handle).font(.subheadline.weight(.bold)).foregroundStyle(Color.lime)
                Text(text).font(.subheadline)
            }
        }
    }
}
