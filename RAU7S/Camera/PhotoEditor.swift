import SwiftUI

private enum StudioTool: String, CaseIterable, Identifiable {
    case look, adjust, text, stickers, draw, music
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .look: "Filtry"
        case .adjust: "Dopracuj"
        case .text: "Tekst"
        case .stickers: "Naklejki"
        case .draw: "Rysuj"
        case .music: "Muzyka"
        }
    }

    var symbol: String {
        switch self {
        case .look: "camera.filters"
        case .adjust: "slider.horizontal.3"
        case .text: "textformat"
        case .stickers: "face.smiling"
        case .draw: "scribble.variable"
        case .music: "music.note"
        }
    }

    /// How much room its choices take under the photo on the folded screen.
    var height: CGFloat {
        switch self {
        case .look: 122
        case .adjust: 196
        case .text: 0
        case .stickers: 206
        case .draw: 136
        case .music: 262
        }
    }
}

/// The studio: the photo with everything that can be put on it, then the caption. The recording around the shutter
/// stays exactly as it was taken.
@MainActor
struct PhotoEditor: View {
    let shot: CapturedShot
    let retake: () -> Void
    let publish: @MainActor (NewPhoto) -> Void

    @EnvironmentObject private var store: SocialStore
    @State private var tool: StudioTool? = .look
    @State private var adjustments = PhotoAdjustments()
    @State private var preview: CGImage?
    @State private var art = Artwork()
    @State private var selected: UUID?
    @State private var brush = Brush.pen
    @State private var ink = 2
    @State private var width = 0.014
    @State private var music: PostMusic?
    /// The words being written: a new sticker, or one that is on the photo already.
    @State private var composing: Sticker?
    @State private var captioning = false
    @State private var caption = ""
    @State private var writing = false
    /// The friend asked to add their photo of the same moment.
    @State private var partner: Person?
    @State private var playing = false
    @State private var leaving = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                if proxy.size.width > proxy.size.height * 1.1 {
                    HStack(spacing: 0) {
                        canvas.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
                        VStack(spacing: 0) {
                            if captioning {
                                captionPanel
                            } else {
                                panel(wide: true).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                dock
                            }
                        }
                        .padding(.vertical, 12)
                        .frame(width: min(380, proxy.size.width * 0.42))
                        .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .padding(.vertical, 12).padding(.trailing, 12)
                    }
                } else {
                    VStack(spacing: 0) {
                        canvas.padding(.horizontal, 10).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if captioning {
                            // The photo makes room for the keyboard; the caption is what matters now.
                            captionPanel.frame(height: min(writing ? 240 : 270, proxy.size.height * 0.62))
                        } else {
                            if let tool, tool.height > 0 {
                                panel(wide: false)
                                    .frame(height: min(tool.height, proxy.size.height * 0.48))
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                            dock
                        }
                    }
                }
            }
            .animation(.snappy(duration: 0.28), value: tool)
            .animation(.snappy(duration: 0.28), value: captioning)
            .background(Color.black.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if captioning {
                        Button { writing = false; captioning = false } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Wstecz")
                    } else {
                        Button {
                            if untouched { leave() } else { leaving = true }
                        } label: { Image(systemName: "arrow.counterclockwise") }
                        .accessibilityLabel("Powtórz zdjęcie")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if saving {
                        RaulsLoader(size: 26, ink: .white)
                    } else if captioning {
                        Button(action: save) { Text("Opublikuj").fontWeight(.semibold) }
                    } else {
                        Button { selected = nil; captioning = true } label: { Text("Dalej").fontWeight(.semibold) }
                    }
                }
            }
            .toolbar(composing == nil ? .visible : .hidden, for: .navigationBar)
        }
        .overlay {
            if let sticker = composing { composer(sticker).transition(.opacity) }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .preferredColorScheme(.dark)
        .disabled(saving)
        .interactiveDismissDisabled()
        .task(id: adjustments) {
            if adjustments == PhotoAdjustments() { preview = nil; return }
            let image = await PhotoProcessor.shared.preview(shot.photo, settings: adjustments)
            if !Task.isCancelled { preview = image }
        }
        .onDisappear { MusicPlayer.shared.stop(for: SongPicker.owner) }
        #if DEBUG
        .onAppear(perform: pose)
        #endif
        .confirmationDialog("Zrobić zdjęcie od nowa?", isPresented: $leaving, titleVisibility: .visible) {
            Button("Od nowa", role: .destructive, action: leave)
            Button("Anuluj", role: .cancel) {}
        } message: { Text("To, co dodasz do tego zdjęcia, zniknie razem z nim.") }
        .alert("Nie udało się zapisać zmian", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private var untouched: Bool { art.isEmpty && music == nil && adjustments == PhotoAdjustments() }

    private func leave() {
        shot.recording.cancel()
        MusicPlayer.shared.stop(for: SongPicker.owner)
        retake()
    }

    // MARK: The photo

    private var canvas: some View {
        StudioCanvas(image: preview ?? shot.photo, art: $art, selected: $selected,
                     pen: tool == .draw && !captioning ? (brush: brush, ink: ink, width: CGFloat(width)) : nil,
                     editable: !captioning && !playing) { sticker in
            if case .text = sticker.content { composing = sticker }
        }
        .overlay(alignment: .bottom) {
            if music?.words == true {
                GeometryReader { proxy in
                    let scale = min(1, proxy.size.width / 340)
                    RunningWords(owner: SongPicker.owner, size: 20 * scale)
                        .padding(.horizontal, 14).padding(.bottom, 52)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
                }
                .allowsHitTesting(false)
            }
        }
        .overlay {
            if playing { LivePlayer(source: .recording(shot.recording)) { playing = false } }
        }
        .overlay(alignment: .bottomLeading) {
            // Out of the way while something is being drawn there.
            if !playing, tool != .draw || captioning {
                Button { playing = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill").font(.caption2)
                        Wordmark().frame(width: 40, height: 10)
                    }
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(.black.opacity(0.5), in: Capsule())
                    .overlay { Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 0.8) }
                    .padding(12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Odtwórz moment")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: Tools

    private var dock: some View {
        HStack(spacing: 0) {
            ForEach(StudioTool.allCases) { item in
                let on = tool == item
                Button {
                    selected = nil
                    if item == .text { composing = Sticker(content: .text("", .bold, ink: 0, plate: false)); return }
                    // The open one tapped again folds away, and the photo gets the whole room.
                    tool = on ? nil : item
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol).font(.system(size: 19, weight: .medium)).frame(height: 24)
                        Text(item.title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(.white.opacity(on ? 1 : 0.62))
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .background(.white.opacity(on ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if marked(item) { Circle().fill(Color.brand).frame(width: 7, height: 7).padding(8) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .sensoryFeedback(.selection, trigger: tool)
    }

    /// A blue dot says which tools have left something on the photo.
    private func marked(_ item: StudioTool) -> Bool {
        switch item {
        case .look: return adjustments.look != .original
        case .adjust:
            var plain = PhotoAdjustments()
            plain.look = adjustments.look
            return adjustments != plain
        case .text: return art.stickers.contains { if case .text = $0.content { return true } else { return false } }
        case .stickers: return art.stickers.contains { if case .text = $0.content { return false } else { return true } }
        case .draw: return !art.strokes.isEmpty
        case .music: return music != nil
        }
    }

    @ViewBuilder private func panel(wide: Bool) -> some View {
        switch tool {
        case .look: looks(wide: wide)
        case .adjust: sliders
        case .stickers: stickerShelf
        case .draw: pens
        case .music: SongPicker(music: $music).padding(.top, 6)
        case .text, nil:
            if wide {
                VStack(spacing: 12) {
                    Wordmark().frame(width: 88, height: 22).foregroundStyle(.white.opacity(0.35))
                    Text("Wybierz, co dodać do zdjęcia").font(.subheadline).foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder private func looks(wide: Bool) -> some View {
        let buttons = ForEach(FilmLook.allCases, id: \.self) { look in
            LookButton(look: look, original: shot.photo, selected: adjustments.look == look) { adjustments.look = look }
        }
        if wide {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) { buttons }
                    .padding(.horizontal, 16).padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 8) { buttons.frame(width: 70) }.padding(.horizontal, 14)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var sliders: some View {
        ScrollView {
            VStack(spacing: 6) {
                slider("Jasność", "sun.max", \.light, -1...1)
                slider("Kontrast", "circle.lefthalf.filled", \.contrast, -1...1)
                slider("Kolory", "drop.halffull", \.color, -1...1)
                slider("Ciepło", "thermometer.medium", \.warmth, -1...1)
                slider("Poświata", "sparkles", \.glow, 0...1)
                slider("Winieta", "circle.dashed", \.vignette, 0...1)
                slider("Ziarno", "circle.grid.3x3", \.grain, 0...1)
                if marked(.adjust) {
                    Button("Przywróć") {
                        var plain = PhotoAdjustments()
                        plain.look = adjustments.look
                        adjustments = plain
                    }
                    .font(.subheadline.weight(.semibold)).buttonStyle(.plain).frame(minHeight: 40)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func slider(_ title: LocalizedStringKey, _ icon: String, _ path: WritableKeyPath<PhotoAdjustments, Double>,
                        _ range: ClosedRange<Double>) -> some View {
        let value = adjustments[keyPath: path]
        return HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 22)
            Text(title).frame(width: 74, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
            Slider(value: Binding(
                get: { adjustments[keyPath: path] },
                // Close to the middle it rests there, so it is easy to put back.
                set: { adjustments[keyPath: path] = abs($0) < 0.05 ? 0 : $0 }
            ), in: range)
            .tint(Color.brand)
            .accessibilityLabel(title)
            Text(value, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().foregroundStyle(.white.opacity(value == 0 ? 0.4 : 0.9))
                .frame(width: 50, alignment: .trailing)
        }
        .font(.footnote.weight(.medium))
        .frame(minHeight: 40)
    }

    private static let emoji = ["❤️", "🔥", "😂", "😍", "🥹", "😎", "🤩", "🥳", "😭", "😮", "🤯", "🫶", "👏", "🙌", "💪", "✌️",
                                "🤘", "👀", "💯", "✨", "⚡️", "🌈", "☀️", "🌙", "⭐️", "🌊", "🏔️", "🌸", "🍀", "🍕", "🍔", "🍦",
                                "☕️", "🍻", "🎂", "🎉", "🎁", "🎈", "🎵", "🎧", "🎮", "⚽️", "🏀", "🚗", "✈️", "🏝️", "🐶", "🐱",
                                "🦋", "👑", "💎", "🕶️", "💋", "💥", "💙", "💚", "💛", "🖤", "🤍", "💔"]

    private var stickerShelf: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    special(.logo) { Wordmark().frame(width: 60, height: 15) }
                    special(.date(Date().formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits)))) {
                        Label("Data", systemImage: "calendar")
                    }
                    special(.time(Date().formatted(date: .omitted, time: .shortened))) {
                        Label("Godzina", systemImage: "clock")
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 4)], spacing: 4) {
                    ForEach(Self.emoji, id: \.self) { sign in
                        Button { add(.emoji(sign)) } label: {
                            Text(verbatim: sign).font(.system(size: 32)).frame(height: 46).frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14).padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }

    private func special(_ content: Sticker.Content, @ViewBuilder label: () -> some View) -> some View {
        let face = label()
        return Button { add(content) } label: {
            face
                .font(.footnote.weight(.semibold)).lineLimit(1)
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func add(_ content: Sticker.Content) {
        // Each next one lands a little aside, so they do not hide one another.
        let place = Double(art.stickers.count % 5) - 2
        let sticker = Sticker(content: content, center: CGPoint(x: 0.5 + place * 0.06, y: 0.42 + place * 0.05))
        withAnimation(.bouncy(duration: 0.3)) { art.stickers.append(sticker) }
        selected = sticker.id
    }

    private var pens: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Brush.allCases) { item in
                    Button { brush = item } label: {
                        Label(item.title, systemImage: item.symbol)
                            .font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(brush == item ? .black : .white)
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .background(.white.opacity(brush == item ? 1 : 0.12), in: Capsule())
                    }
                    .accessibilityAddTraits(brush == item ? .isSelected : [])
                }
                Button { _ = art.strokes.popLast() } label: {
                    Image(systemName: "arrow.uturn.backward").frame(width: 40, height: 38).contentShape(Rectangle())
                }
                .accessibilityLabel("Cofnij")
                .disabled(art.strokes.isEmpty).opacity(art.strokes.isEmpty ? 0.35 : 1)
                Button { art.strokes = [] } label: {
                    Image(systemName: "trash").frame(width: 40, height: 38).contentShape(Rectangle())
                }
                .accessibilityLabel("Usuń rysunek")
                .disabled(art.strokes.isEmpty).opacity(art.strokes.isEmpty ? 0.35 : 1)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            InkRow(ink: $ink)
            HStack(spacing: 12) {
                Circle().frame(width: 5, height: 5)
                Slider(value: $width, in: 0.004...0.05).tint(Ink.color(ink == 1 ? 0 : ink)).accessibilityLabel("Grubość")
                Circle().frame(width: 16, height: 16)
            }
            .padding(.horizontal, 18)
        }
        .padding(.top, 4)
    }

    private func composer(_ sticker: Sticker) -> some View {
        var words = "", lettering = Lettering.bold, ink = 0, plate = false
        if case .text(let text, let face, let color, let back) = sticker.content {
            (words, lettering, ink, plate) = (text, face, color, back)
        }
        return TextComposer(words: words, lettering: lettering, ink: ink, plate: plate,
                            cancel: { withAnimation { composing = nil } }) { text, face, color, back in
            var new = sticker
            new.content = .text(text, face, ink: color, plate: back)
            withAnimation {
                if let index = art.stickers.firstIndex(where: { $0.id == sticker.id }) { art.stickers[index] = new }
                else { art.stickers.append(new) }
                composing = nil
            }
            selected = new.id
        }
        .id(sticker.id)
    }

    // MARK: The caption

    private var captionPanel: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(alignment: .bottom, spacing: 8) {
                    MentionButton(text: $caption).padding(.bottom, 4)
                    TagButton(text: $caption).padding(.bottom, 4)
                    TagField(placeholder: "Dodaj opis…", text: $caption, focused: $writing)
                        .padding(.horizontal, 14).padding(.vertical, 2)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                MentionSuggestions(text: $caption)
                TagSuggestions(text: $caption)
                if !writing {
                    sharedMoment
                    HStack(alignment: .top, spacing: 10) {
                        Wordmark().frame(width: 40, height: 16)
                        Text("Chwila sprzed i po zdjęciu publikuje się razem z nim, bez dźwięku. Widzą ją tylko znajomi.")
                    }
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }

    /// A shared moment: one friend is asked to add a photo of the same moment, and the two become one post.
    @ViewBuilder private var sharedMoment: some View {
        if let target = store.jointTarget {
            Label("Twoje zdjęcie dołączy do posta: \(store.nick(target.author))", systemImage: "person.2.fill")
                .font(.footnote.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if !store.friends.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Menu {
                    ForEach(store.friends, id: \.self) { person in
                        Button(store.name(person)) { partner = person }
                    }
                    if partner != nil {
                        Divider()
                        Button("Bez wspólnego momentu") { partner = nil }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "person.2.fill")
                        Text("Wspólny moment").fontWeight(.semibold)
                        Spacer(minLength: 8)
                        Text(partner.map { store.name($0) } ?? String(localized: "Wybierz")).lineLimit(1)
                            .foregroundStyle(.white.opacity(partner == nil ? 0.6 : 1))
                        Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if partner != nil {
                    Text("Ta osoba dostanie powiadomienie i ma 15 minut na swoje zdjęcie. Pokażemy oba w jednym poście.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.65))
                }
            }
        }
    }

    private func save() {
        guard !saving else { return }
        writing = false
        saving = true
        MusicPlayer.shared.stop(for: SongPicker.owner)
        Task {
            do {
                let main = try await PhotoProcessor.shared.encode(shot.photo, settings: adjustments,
                                                                  overlay: art.rendered(over: shot.photo))
                // Nearly always written by now; if not, this is the only place that waits for it.
                let recording = try await shot.recording.value
                publish(NewPhoto(main: main, live: recording,
                                 caption: caption.trimmingCharacters(in: .whitespacesAndNewlines),
                                 partner: partner, music: music))
            } catch {
                saving = false
                self.error = error.localizedDescription
            }
        }
    }

    #if DEBUG
    /// Something of everything on the photo, for the pictures of tools/screens.sh.
    private func pose() {
        guard let screen = ScreenTour.screen, screen.hasPrefix("studio") else { return }
        art.stickers = [
            Sticker(content: .text("Najlepszy dzień", .bold, ink: 0, plate: false), center: CGPoint(x: 0.5, y: 0.2)),
            Sticker(content: .text("lato", .hand, ink: 1, plate: true), center: CGPoint(x: 0.24, y: 0.36), angle: .degrees(-9)),
            Sticker(content: .emoji("🔥"), center: CGPoint(x: 0.8, y: 0.36), scale: 1.2, angle: .degrees(12)),
            Sticker(content: .logo, center: CGPoint(x: 0.72, y: 0.9), scale: 0.8),
            Sticker(content: .date("22.12.26"), center: CGPoint(x: 0.76, y: 0.08)),
        ]
        art.strokes = Brush.allCases.enumerated().map { row, brush in
            PenStroke(brush: brush, ink: 2 + row, width: 0.016, points: (0...30).map {
                let x = Double($0) / 30
                return CGPoint(x: 0.15 + 0.7 * x, y: 0.5 + 0.08 * Double(row) + 0.025 * sin(x * 12))
            })
        }
        if let song = SongBook.all.first { music = PostMusic(song: song.id, start: song.start) }
        switch screen {
        case "studio-adjust": tool = .adjust; adjustments.light = 0.3; adjustments.warmth = 0.5; adjustments.grain = 0.4
        case "studio-stickers": tool = .stickers
        case "studio-draw": tool = .draw
        case "studio-songs": tool = .music; music = nil
        case "studio-music":
            tool = .music
            if let song = SongBook.all.first { MusicPlayer.shared.play(song, from: song.start, for: SongPicker.owner) }
        case "studio-caption": captioning = true
        case "studio-text": composing = art.stickers[1]
        default: break
        }
    }
    #endif
}

private struct LookButton: View {
    let look: FilmLook
    let original: CGImage
    let selected: Bool
    let action: () -> Void
    @State private var thumbnail: CGImage?

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Color.clear
                    .aspectRatio(0.8, contentMode: .fit)
                    .overlay {
                        Image(decorative: thumbnail ?? original, scale: 1)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(.white.opacity(selected ? 1 : 0), lineWidth: 2)
                    }
                Text(LocalizedStringKey(look.rawValue))
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.67))
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .task {
            thumbnail = await PhotoProcessor.shared.preview(original,
                                                           settings: PhotoAdjustments(look: look),
                                                           thumbnail: true)
        }
    }
}
