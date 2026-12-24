import SwiftUI

/// Songs to choose from, and for the chosen one the fifteen seconds of it that go with the photo.
@MainActor
struct SongPicker: View {
    static let owner = "studio"

    @Binding var music: PostMusic?
    @ObservedObject private var player = MusicPlayer.shared
    @State private var query = ""
    @State private var browsing = false
    /// The kind of songs shown; nil for all of them.
    @State private var kind: String?

    var body: some View {
        if let music, let song = SongBook.song(music.song), !browsing {
            fragment(song, music)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.6))
                TextField("Tytuł, wykonawca albo słowa", text: $query)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if music != nil {
                    Button { browsing = false } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.6))
                        .accessibilityLabel("Zamknij listę")
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 14).frame(height: 38)
            .background(.white.opacity(0.1), in: Capsule())
            .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    chip("Wszystkie", nil)
                    ForEach(Song.kinds, id: \.self) { chip(Self.mood($0), $0) }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
            ScrollView {
                LazyVStack(spacing: 2) {
                    let found = SongBook.all.filter { (kind == nil || $0.mood == kind) && $0.matches(query) }
                    ForEach(found) { row($0) }
                    if found.isEmpty {
                        Text("Brak takiej piosenki").font(.subheadline).foregroundStyle(.white.opacity(0.6)).padding(.top, 20)
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func chip(_ title: LocalizedStringKey, _ value: String?) -> some View {
        let chosen = kind == value
        return Button { kind = value } label: {
            Text(title).font(.footnote.weight(.semibold))
                .foregroundStyle(chosen ? .black : .white)
                .padding(.horizontal, 12).frame(height: 32)
                .background(.white.opacity(chosen ? 1 : 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func row(_ song: Song) -> some View {
        let playing = player.owner == Self.owner && player.song == song
        return HStack(spacing: 12) {
            Button {
                if playing { player.stop(for: Self.owner) } else { player.play(song, from: song.start, for: Self.owner) }
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.subheadline)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(playing ? 0.26 : 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .accessibilityLabel(playing ? LocalizedStringKey("Zatrzymaj muzykę") : LocalizedStringKey("Odtwórz muzykę"))
            Button {
                music = PostMusic(song: song.id, start: song.start, words: music?.words ?? true)
                browsing = false
                player.play(song, from: song.start, for: Self.owner)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: song.title).font(.subheadline.weight(.semibold))
                        Text(verbatim: song.artist).font(.caption).foregroundStyle(.white.opacity(0.6))
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    if !song.lines.isEmpty {
                        Image(systemName: "quote.bubble").font(.caption).foregroundStyle(.white.opacity(0.6))
                            .accessibilityLabel("Z tekstem")
                    }
                    if kind == nil {
                        Text(Self.mood(song.mood)).font(.caption).foregroundStyle(.white.opacity(0.6))
                    }
                    Image(systemName: music?.song == song.id ? "checkmark.circle.fill" : "plus.circle").font(.title3)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6).frame(height: 52)
    }

    static func mood(_ mood: String) -> LocalizedStringKey {
        switch mood {
        case "funny": "Śmieszne"
        case "hiphop": "Hip-hop"
        case "dance": "Elektronika"
        case "groove": "Funk i jazz"
        case "holiday": "Święta"
        case "happy": "Wesołe"
        case "strong": "Mocne"
        case "calm": "Spokojne"
        default: "Smutne"
        }
    }

    private func fragment(_ song: Song, _ music: PostMusic) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: song.title).font(.subheadline.weight(.semibold))
                    Text(verbatim: song.artist).font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Button("Zmień") { browsing = true }.font(.subheadline.weight(.semibold))
                Button {
                    self.music = nil
                    player.stop(for: Self.owner)
                } label: {
                    Image(systemName: "trash").frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .accessibilityLabel("Usuń muzykę")
            }
            .buttonStyle(.plain)
            Text("Przesuń, żeby wybrać 15 sekund. Od \(Self.clock(music.start)) do \(Self.clock(music.start + Song.clip))")
                .font(.caption).foregroundStyle(.white.opacity(0.7)).monospacedDigit()
            FragmentPicker(song: song, start: music.start) { start, ended in
                self.music?.start = start
                if ended { player.play(song, from: start, for: Self.owner) }
                else { player.stop(for: Self.owner) }
            }
            .frame(height: 54)
            if song.lines.isEmpty {
                Spacer(minLength: 0)
            } else {
                Toggle("Tekst piosenki na zdjęciu", isOn: Binding(
                    get: { self.music?.words ?? true }, set: { self.music?.words = $0 }
                ))
                .font(.subheadline).tint(Color.brand)
                // The words of the fragment, to find the right place without listening to all of it.
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(song.lines(from: music.start), id: \.at) { line in
                            Text(verbatim: line.text).font(.footnote).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private static func clock(_ seconds: Double) -> String {
        String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

/// The whole song as bars, one a second, sliding under a frame that is fifteen of them wide.
private struct FragmentPicker: View {
    let song: Song
    let start: Double
    /// The new start; true once the finger has let go.
    let change: (Double, Bool) -> Void
    @State private var origin: Double?

    var body: some View {
        GeometryReader { proxy in
            let frame = min(210, proxy.size.width * 0.62)
            let second = frame / Song.clip
            let edge = (proxy.size.width - frame) / 2
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(song.levels.indices, id: \.self) { index in
                        let inside = Double(index) >= start - 0.5 && Double(index) < start + Song.clip - 0.5
                        Capsule().fill(.white.opacity(inside ? 1 : 0.32))
                            .frame(width: second * 0.5, height: max(5, 36 * song.levels[index]))
                            .frame(width: second)
                    }
                }
                .fixedSize()
                .offset(x: edge - start * second)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.brand, lineWidth: 3)
                    .frame(width: frame)
                    .offset(x: edge)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let from = origin ?? start
                        origin = from
                        change(song.clamped(from - value.translation.width / second), false)
                    }
                    .onEnded { _ in
                        origin = nil
                        change((start * 10).rounded() / 10, true)
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Początek fragmentu")
        .accessibilityValue(Text(verbatim: "\(Int(start)) s"))
        .accessibilityAdjustableAction { direction in
            change(song.clamped(start + (direction == .increment ? 5 : -5)), true)
        }
    }
}
