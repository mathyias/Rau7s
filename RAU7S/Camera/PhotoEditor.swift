import SwiftUI

private enum StudioTool: String, CaseIterable, Identifiable {
    case text, stickers, draw, music, look
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .look: "Filtry"
        case .text: "Tekst"
        case .stickers: "Naklejki"
        case .draw: "Rysuj"
        case .music: "Muzyka"
        }
    }

    var symbol: String {
        switch self {
        case .look: "camera.filters"
        case .text: "textformat"
        case .stickers: "face.smiling"
        case .draw: "scribble.variable"
        case .music: "music.note"
        }
    }

    /// How high the plate with its choices is, over the bottom of the photo, on the folded screen.
    var height: CGFloat {
        switch self {
        case .look: 122
        case .text: 0
        case .stickers: 206
        case .draw: 0
        case .music: 262
        }
    }
}

/// The studio, one page: the photo, what can be put on it, the caption and the way out to everybody.
@MainActor
struct PhotoEditor: View {
    let shot: CapturedShot
    let retake: () -> Void
    let publish: @MainActor (NewPhoto) -> Void

    @EnvironmentObject private var store: SocialStore
    @Environment(\.railColumn) private var column
    /// Folded, nothing is open at first and the photo has the screen to itself.
    @State private var tool: StudioTool?
    /// Something is being drawn or moved on the photo: everything that lies over it gets out of the way.
    @State private var busy = false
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
    /// The sliders instead of the looks.
    @State private var tuning = false
    @State private var caption = ""
    @State private var writing = false
    /// The sound the film was taken with. A song takes its place.
    @State private var keepsSound = true
    @State private var leaving = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let inset = proxy.safeAreaInsets
                let screen = CGSize(width: proxy.size.width + inset.leading + inset.trailing,
                                    height: proxy.size.height + inset.top + inset.bottom)
                let wide = screen.width > screen.height * 1.1
                // The photo as large as the screen lets it be: edge to edge across the folded one, the whole height of the
                // unfolded one. The tools lie over it or beside it and never make it smaller.
                let width = min(screen.width, screen.height * 0.8)
                Group {
                    if wide {
                        sidePanel
                            .frame(width: min(400, max(240, proxy.size.width + inset.leading - width - 24)))
                            .padding(12)
                            // Without the column of the clock the tiles need room of their own.
                            .padding(.trailing, column > 0 ? 0 : Rail.width)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            .rail(clear: Rail.low, always: true) {
                                if composing == nil {
                                    next
                                    back
                                }
                            }
                    } else {
                        bottomTools(room: proxy.size.height)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            // The strip with the clock ends high above the tools: down here the whole width is theirs.
                            .ignoresSafeArea(.container, edges: .horizontal)
                            .opacity(busy ? 0 : 1)
                            .allowsHitTesting(!busy)
                            .animation(.easeOut(duration: 0.15), value: busy)
                    }
                }
                .background {
                    GeometryReader { whole in
                        canvas(wide: wide)
                            .frame(width: width, height: width * 1.25)
                            .position(x: wide ? width / 2 : whole.size.width / 2, y: width * 0.625)
                    }
                    .ignoresSafeArea()
                }
            }
            .animation(.snappy(duration: 0.28), value: tool)
            .animation(.snappy(duration: 0.28), value: writing)
            .background(Color.black.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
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
        .confirmationDialog(shot.imported ? LocalizedStringKey("Wrócić do aparatu?")
                            : shot.film == nil ? LocalizedStringKey("Zrobić zdjęcie od nowa?")
                            : LocalizedStringKey("Nagrać film od nowa?"), isPresented: $leaving, titleVisibility: .visible) {
            Button(shot.imported ? LocalizedStringKey("Odrzuć zmiany") : LocalizedStringKey("Od nowa"), role: .destructive, action: leave)
            Button("Anuluj", role: .cancel) {}
        } message: {
            Text(shot.imported ? LocalizedStringKey("To, co dodasz do tego posta, zniknie. Oryginał zostaje w galerii.")
                 : shot.film == nil ? LocalizedStringKey("To, co dodasz do tego zdjęcia, zniknie razem z nim.")
                 : LocalizedStringKey("Film i to, co do niego dodasz, zniknie."))
        }
        .alert("Nie udało się zapisać zmian", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private var sidePanel: some View {
        VStack(spacing: 12) {
            captionBox(lines: 5).padding(.horizontal, 14)
            if !writing {
                Rectangle().fill(.white.opacity(0.12)).frame(height: 1)
                panel(tool ?? .look, wide: true).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                dock(current: tool ?? .look)
            }
        }
        .padding(.top, 14).padding(.bottom, writing ? 14 : 8)
        .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var back: some View {
        Button {
            if untouched { leave() } else { leaving = true }
        } label: { Image(systemName: shot.imported ? "xmark" : "arrow.counterclockwise") }
        .accessibilityLabel(shot.imported ? LocalizedStringKey("Anuluj") : shot.film == nil
                            ? LocalizedStringKey("Powtórz zdjęcie") : LocalizedStringKey("Nagraj od nowa"))
    }

    @ViewBuilder private var next: some View {
        if saving {
            RailBusy()
        } else {
            Button(action: save) { RailLabel("Opublikuj", "arrow.up") }
        }
    }

    /// Folded: the tools stand under the thumb, in the column of the clock, and the caption with the way out is one line
    /// below the photo. Whatever is opened takes their place and gives it back with its tick.
    private func bottomTools(room: CGFloat) -> some View {
        let edge = Rail.middle(column) - Rail.width / 2 - 8
        return VStack(alignment: .trailing, spacing: Rail.gap) {
            if writing {
                captionBox(lines: 3).padding(12).modifier(Plate())
            } else if tool == .draw {
                // Drawing has the photo to itself: only the pens stay, low on the screen, with a tick to leave them.
                pens(wide: false).padding(.vertical, 10).modifier(Plate())
            } else if let tool, tool.height > 0 {
                VStack(spacing: 10) {
                    HStack {
                        if tool == .look { lookSwitch } else { Text(tool.title).font(.display(15)) }
                        Spacer(minLength: 8)
                        tick { self.tool = nil }
                    }
                    .padding(.horizontal, 14)
                    panel(tool, wide: false).frame(maxHeight: .infinity, alignment: .top)
                }
                .padding(.vertical, 10)
                .frame(height: min((tool == .look && tuning ? 196 : tool.height) + 68, room * 0.6))
                .modifier(Plate())
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if composing == nil {
                VStack(spacing: Rail.gap) {
                    ForEach(StudioTool.allCases) { item in
                        Button { open(item) } label: {
                            VStack(spacing: 3) {
                                Image(systemName: item.symbol).font(.system(size: 17, weight: .semibold)).frame(height: 20)
                                Text(item.title).font(.system(size: 9.5, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .padding(.horizontal, 3)
                            .overlay(alignment: .topTrailing) {
                                if marked(item) { Circle().fill(Color.brand).frame(width: 7, height: 7).offset(x: 2, y: -2) }
                            }
                        }
                    }
                    back
                }
                .railTiles()
                .padding(.trailing, edge)
                HStack(spacing: Rail.gap) {
                    captionLine
                    next.railTiles()
                }
                .padding(.trailing, edge)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 8).padding(.bottom, 6)
    }

    private func open(_ item: StudioTool) {
        selected = nil
        if item == .text { composing = Sticker(content: .text("", .bold, ink: 0, plate: false)); return }
        // The open one tapped again folds away.
        tool = tool == item ? nil : item
    }

    /// Closes what is open.
    private func tick(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "checkmark").font(.subheadline.weight(.bold))
                .frame(width: 48, height: 38)
                .background(Color.brand, in: Tile())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Gotowe")
    }

    /// Ready looks, or the photo set by hand.
    private var lookSwitch: some View {
        HStack(spacing: 6) {
            ForEach([false, true], id: \.self) { hand in
                Button { withAnimation(.snappy(duration: 0.2)) { tuning = hand } } label: {
                    Text(hand ? LocalizedStringKey("Dopracuj") : LocalizedStringKey("Filtry"))
                        .font(.footnote.weight(.bold)).lineLimit(1)
                        .foregroundStyle(tuning == hand ? .black : .white)
                        .padding(.horizontal, 14).frame(height: 34)
                        .background(.white.opacity(tuning == hand ? 1 : 0.12), in: Tile())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tuning == hand ? .isSelected : [])
            }
        }
    }

    private var untouched: Bool { caption.isEmpty && art.isEmpty && music == nil && adjustments == PhotoAdjustments() }

    private func leave() {
        shot.film?.discard()
        MusicPlayer.shared.stop(for: SongPicker.owner)
        retake()
    }

    // MARK: The photo

    private func canvas(wide: Bool) -> some View {
        let covered = !wide && (writing || tool != nil)
        return StudioCanvas(image: preview ?? shot.photo, art: $art, selected: $selected, busy: $busy,
                     pen: tool == .draw && !writing ? (brush: brush, ink: ink, width: CGFloat(width)) : nil,
                     editable: !writing, moving: {
            if let film = shot.film {
                StudioFilm(film: film, adjustments: adjustments,
                           heard: keepsSound && music == nil && composing == nil,
                           paused: saving)
            }
        }) { sticker in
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
        .overlay(alignment: .bottomLeading) {
            if let film = shot.film, film.sound, music == nil, !busy, !covered, tool != .draw {
                Button { keepsSound.toggle() } label: {
                    Image(systemName: keepsSound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.footnote.weight(.semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 36, height: 32)
                        .background(.black.opacity(0.5), in: Tile())
                        .overlay { Tile().strokeBorder(.white.opacity(0.25), lineWidth: 0.8) }
                        .padding(12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(keepsSound ? LocalizedStringKey("Usuń dźwięk z filmu") : LocalizedStringKey("Zostaw dźwięk filmu"))
            }
        }
        .overlay(alignment: .topLeading) {
            if let target = store.challengeTarget, !busy, !covered {
                Label("Trenduj z \(store.nick(target.author))", systemImage: "arrow.up.forward")
                    .font(.footnote.weight(.semibold)).lineLimit(1)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(.black.opacity(0.5), in: Tile())
                    .padding(14)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            // While the caption is written a tap on the photo puts the keyboard away.
            if writing {
                Color.clear.contentShape(Rectangle()).onTapGesture { writing = false }.accessibilityHidden(true)
            }
        }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: wide ? 0 : 26, bottomTrailingRadius: wide ? 0 : 26, style: .continuous))
    }

    // MARK: Tools

    private func dock(current: StudioTool?) -> some View {
        HStack(spacing: 0) {
            ForEach(StudioTool.allCases) { item in
                let on = current == item
                Button { open(item) } label: {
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

    /// A dot says which tools have left something on the photo.
    private func marked(_ item: StudioTool) -> Bool {
        switch item {
        case .look: return adjustments != PhotoAdjustments()
        case .text: return art.stickers.contains { if case .text = $0.content { return true } else { return false } }
        case .stickers: return art.stickers.contains { if case .text = $0.content { return false } else { return true } }
        case .draw: return !art.strokes.isEmpty
        case .music: return music != nil
        }
    }

    @ViewBuilder private func panel(_ tool: StudioTool, wide: Bool) -> some View {
        switch tool {
        case .look:
            VStack(spacing: 10) {
                if wide { lookSwitch.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16) }
                if tuning { sliders } else { looks(wide: wide) }
            }
        case .stickers: stickerShelf
        case .draw: pens(wide: true)
        case .music: SongPicker(music: $music).padding(.top, 6)
        case .text: EmptyView()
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

    /// Something is set by hand.
    private var tuned: Bool {
        var plain = PhotoAdjustments()
        plain.look = adjustments.look
        return adjustments != plain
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
                if tuned {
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

    private func pens(wide: Bool) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Brush.allCases) { item in
                    Button { brush = item } label: {
                        Image(systemName: item.symbol).font(.body.weight(.semibold))
                            .foregroundStyle(brush == item ? .black : .white)
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .background(.white.opacity(brush == item ? 1 : 0.12), in: Tile())
                    }
                    .accessibilityLabel(item.title)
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
                if !wide {
                    tick { tool = nil }
                }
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

    /// The caption at rest, folded: one line under the photo. A tap opens the keyboard.
    private var captionLine: some View {
        Button { selected = nil; writing = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "pencil").font(.subheadline.weight(.bold))
                if caption.isEmpty { Text("Dodaj opis…").foregroundStyle(.white.opacity(0.7)) }
                else { MentionText(caption, linked: false) }
            }
            .font(.subheadline).lineLimit(1)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: Rail.height)
            .liquidGlass(Tile())
            .contentShape(Tile())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dodaj opis…")
        .accessibilityValue(caption)
    }

    /// Where the caption is written. While the keyboard is up, the tick puts it away and the post can go out at once.
    private func captionBox(lines: Int) -> some View {
        VStack(spacing: 10) {
            if writing {
                MentionSuggestions(text: $caption).padding(.horizontal, -12)
                TagSuggestions(text: $caption).padding(.horizontal, -12)
            }
            TagField(placeholder: "Dodaj opis…", text: $caption, focused: $writing, maxLines: lines)
                .padding(.horizontal, 14).padding(.vertical, 2)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            HStack(spacing: 8) {
                MentionButton(text: $caption)
                TagButton(text: $caption)
                Spacer(minLength: 0)
                if writing {
                    Button { writing = false } label: {
                        Image(systemName: "keyboard.chevron.compact.down").font(.subheadline.weight(.semibold))
                            .frame(width: 48, height: 38)
                            .background(.white.opacity(0.14), in: Tile())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Schowaj klawiaturę")
                    Button(action: save) {
                        Text("Opublikuj").font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 16).frame(height: 38)
                            .background(Color.brand, in: Tile())
                    }
                    .buttonStyle(.plain)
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
                let overlay = art.rendered(over: shot.photo)
                let main = try await PhotoProcessor.shared.encode(shot.photo, settings: adjustments, overlay: overlay)
                publish(NewPhoto(main: main, caption: caption.trimmingCharacters(in: .whitespacesAndNewlines), music: music,
                                 film: shot.film.map {
                                     FilmRecipe(film: $0, adjustments: adjustments, overlay: overlay,
                                                keepsSound: keepsSound && music == nil)
                                 }))
            } catch {
                saving = false
                self.error = error.localizedDescription
            }
        }
    }

    #if DEBUG
    /// Something of everything on the photo, for the pictures of tools/screens.sh.
    private func pose() {
        guard let screen = ScreenTour.screen,
              screen.hasPrefix("studio") || screen.hasPrefix("film-studio") else { return }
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
        if shot.film == nil, let song = SongBook.all.first { music = PostMusic(song: song.id, start: song.start) }
        switch screen {
        case "studio-adjust": tool = .look; tuning = true; adjustments.light = 0.3; adjustments.warmth = 0.5; adjustments.grain = 0.4
        case "studio-stickers": tool = .stickers
        case "studio-draw": tool = .draw
        case "film-studio-look": tool = .look; adjustments.look = .noir
        case "film-studio-caption": writing = true
        case "studio-look": tool = .look
        case "studio-songs": tool = .music; music = nil
        case "studio-music":
            tool = .music
            if let song = SongBook.all.first { MusicPlayer.shared.play(song, from: song.start, for: SongPicker.owner) }
        case "studio-caption": writing = true
        case "studio-text": composing = art.stickers[1]
        default: break
        }
    }
    #endif
}

/// The dark, slightly see-through ground of the tools that lie over the photo.
private struct Plate: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        content
            .background(.black.opacity(0.88), in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.8).allowsHitTesting(false) }
    }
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
