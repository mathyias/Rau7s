import SwiftUI

/// Settings, "Aktywność": how long the app was open, and what the viewer has liked, written and watched.
struct ActivityView: View {
    @EnvironmentObject private var store: SocialStore
    @State private var week: [DayLog.Day] = []

    var body: some View {
        List {
            Section { WeekChart(week: week).padding(.vertical, 6) } header: {
                Text("Czas w Trendy").foregroundStyle(Color.textSecondary)
            } footer: {
                Text("Liczy go ten telefon i nigdzie go nie wysyła.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
            Section {
                NavigationLink(value: Route.activity(.hearts)) {
                    SettingsRow(icon: "heart", title: "Polubione posty", detail: "Od ostatnio polubionego")
                }
                NavigationLink(value: Route.activity(.comments)) {
                    SettingsRow(icon: "text.bubble", title: "Twoje komentarze", detail: "Wszystko, co masz pod postami")
                }
                NavigationLink(value: Route.activity(.watched)) {
                    SettingsRow(icon: "clock.arrow.circlepath", title: "Ostatnio oglądane", detail: "Wróć do posta, który Ci uciekł")
                }
            } footer: {
                Text("Widzisz to tylko Ty.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
        }
        .settingsPage("Aktywność")
        .onAppear { week = ScreenWeek.of(store.viewer) }
    }
}

enum ActivityPart: Hashable { case all, hearts, comments, watched }

struct ActivityPage: View {
    let part: ActivityPart
    var body: some View {
        switch part {
        case .all: ActivityView()
        case .hearts: LikedPosts()
        case .comments: OwnComments()
        case .watched: WatchedPosts()
        }
    }
}

@MainActor private enum ScreenWeek {
    static func of(_ person: Person) -> [DayLog.Day] {
        #if DEBUG
        // A new simulator has no days behind it.
        if ScreenTour.screen?.hasPrefix("activity") == true {
            return zip(DayLog().week(), [1260, 2880, 0, 3900, 1980, 5040, 2340]).map { DayLog.Day(date: $0.date, seconds: $1) }
        }
        #endif
        return DayClock.shared.log(of: person.id).week()
    }
}

private func spoken(_ seconds: Double, _ width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated) -> String {
    Duration.seconds(seconds > 0 ? max(60, seconds) : 0).formatted(.units(allowed: [.hours, .minutes], width: width, maximumUnitCount: 2))
}

/// Seven days side by side, today in the accent. A tap on a day says how long it was.
private struct WeekChart: View {
    let week: [DayLog.Day]
    @State private var chosen: Date?

    var body: some View {
        let most = max(week.map(\.seconds).max() ?? 0, 60)
        let day = week.first { $0.date == chosen }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: spoken(day?.seconds ?? DayLog.usual(week))).font(.title3.weight(.bold)).monospacedDigit()
                    .contentTransition(.numericText())
                Group {
                    if let day { Text(day.date, format: .dateTime.weekday(.wide).day().month(.wide)) } else { Text("Średnio dziennie w tym tygodniu") }
                }
                .font(.caption).foregroundStyle(Color.textSecondary)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(week) { item in
                    let today = item.id == week.last?.id
                    Button { withAnimation(.snappy) { chosen = chosen == item.date ? nil : item.date } } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(today ? Color.brand : Color.ink.opacity(0.28))
                                .opacity(chosen == nil || chosen == item.date ? 1 : 0.4)
                                .frame(height: item.seconds > 0 ? max(5, 84 * item.seconds / most) : 2)
                                .frame(maxWidth: 34)
                            Text(item.date, format: .dateTime.weekday(.abbreviated)).font(.caption2.weight(today ? .bold : .medium))
                                .foregroundStyle(today ? Color.textPrimary : Color.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, minHeight: 104, alignment: .bottom).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(item.date, format: .dateTime.weekday(.wide)))
                    .accessibilityValue(spoken(item.seconds, .wide))
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .foregroundStyle(Color.textPrimary)
    }
}

/// A page of pictures, or what stands there in their place.
private struct ActivityWall: View {
    let posts: [Post]
    let loading: Bool
    let failed: Bool
    let empty: (title: LocalizedStringKey, symbol: String, text: LocalizedStringKey)
    let more: (() async -> Void)?
    let again: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                PhotoGrid(posts: posts) { post, thumbnail in
                    NavigationLink(value: Route.post(post.id)) { thumbnail }
                        .accessibilityLabel(post.caption.isEmpty ? String(localized: "Otwórz zdjęcie") : post.caption)
                }
                if !loading, !failed, let more { LoadsMore(load: more) }
            }
            .padding(.top, 6).padding(.bottom, 20)
        }
        .overlay { if posts.isEmpty, loading || failed || more == nil { ActivityState(loading: loading, failed: failed, empty: empty, again: again) } }
        .background(Color.canvas.ignoresSafeArea())
    }
}

private struct ActivityState: View {
    let loading: Bool
    let failed: Bool
    let empty: (title: LocalizedStringKey, symbol: String, text: LocalizedStringKey)
    let again: () -> Void

    var body: some View {
        if failed {
            ContentUnavailableView {
                Label("Nie udało się wczytać", systemImage: "wifi.slash")
            } description: { Text("Sprawdź internet i spróbuj jeszcze raz.") } actions: {
                Button("Spróbuj ponownie", action: again).buttonStyle(SoftButton())
            }
        } else if loading {
            TrendyLoader(size: 46)
        } else {
            ContentUnavailableView(empty.title, systemImage: empty.symbol, description: Text(empty.text))
        }
    }
}

private struct LikedPosts: View {
    @EnvironmentObject private var store: SocialStore
    @StateObject private var activity = OwnActivity(.hearts)

    var body: some View {
        // A post that was deleted, or that is for friends only by now, has no picture to show.
        ActivityWall(posts: activity.rows.compactMap { store.library.post($0.post) }.filter { !store.isHidden($0) },
                     loading: !activity.loaded, failed: activity.failed,
                     empty: ("Nie masz jeszcze polubień", "heart", "Stuknij dwa razy w zdjęcie, a znajdziesz je tutaj."),
                     more: activity.more ? { await activity.further(store) } : nil) { Task { await activity.refresh(store) } }
            .centeredTitle("Polubione posty")
            .task { await activity.refresh(store) }
    }
}

private struct WatchedPosts: View {
    @EnvironmentObject private var store: SocialStore
    @State private var ids: [String] = []
    @State private var shown = 0
    @State private var asking = false
    private static let page = 30

    var body: some View {
        ActivityWall(posts: ids.prefix(shown).compactMap { store.library.post($0) }.filter { !store.isHidden($0) },
                     loading: shown == 0 && !ids.isEmpty, failed: false,
                     empty: store.suited ? ("Nic tu jeszcze nie ma", "clock.arrow.circlepath", "Tu znajdziesz posty, które były ostatnio na ekranie.")
                        : ("Historia jest wyłączona", "clock.arrow.circlepath", "Włącz „Dopasuj do mnie” w ustawieniach prywatności, a telefon zacznie ją zapisywać."),
                     more: shown < ids.count && shown > 0 ? { await further() } : nil) {}
            .rail {
                if !ids.isEmpty {
                    Button { asking = true } label: { Image(systemName: "trash") }.accessibilityLabel("Wyczyść historię")
                }
            }
            .centeredTitle("Ostatnio oglądane")
            .task {
                ids = store.history
                if shown == 0 { await further() }
            }
            .choice("Wyczyścić historię?", message: "Znikną stąd oglądane posty. „Dla Ciebie” może znów pokazać te, które już znasz.", isPresented: $asking) {
                Choice("Wyczyść", nil, .destructive) {
                    store.clearHistory()
                    ids = []
                    shown = 0
                }
            }
    }

    private func further() async {
        let next = min(ids.count, shown + Self.page)
        await store.fetch(posts: Array(ids.prefix(next).suffix(next - shown)))
        if !Task.isCancelled { shown = next }
    }
}

/// What the viewer has written, each with the post it stands under. A tap opens the conversation.
private struct OwnComments: View {
    @EnvironmentObject private var store: SocialStore
    @StateObject private var activity = OwnActivity(.comments)

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(activity.rows) { row in
                    if let post = store.library.post(row.post), !store.isHidden(post), let comment = row.comment {
                        NavigationLink(value: Route.comments(post.id)) { line(comment, post) }.buttonStyle(.plain)
                    }
                }
                if activity.loaded, activity.more { LoadsMore { await activity.further(store) } }
            }
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
            .padding(.top, 6).padding(.bottom, 20)
        }
        .overlay {
            if activity.rows.isEmpty {
                ActivityState(loading: !activity.loaded, failed: activity.failed,
                              empty: ("Nie masz jeszcze komentarzy", "text.bubble", "Gdy coś napiszesz pod postem, znajdziesz to tutaj.")) {
                    Task { await activity.refresh(store) }
                }
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .centeredTitle("Twoje komentarze")
        .task { await activity.refresh(store) }
    }

    private func line(_ comment: Comment, _ post: Post) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(store.nick(post.author)).lineLimit(1)
                    if let created = comment.created {
                        Text(verbatim: "·")
                        AgeText(date: created, short: true).lineLimit(1)
                    }
                }
                .font(.caption).foregroundStyle(Color.textSecondary)
                Text(verbatim: comment.gif == nil ? Tags.plain(comment.text) : "GIF").font(.subheadline).foregroundStyle(Color.textPrimary)
                    .lineLimit(3).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Photo(url: store.preview(post), maxSide: 240).frame(width: 48, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
