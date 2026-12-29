import SwiftUI

/// The photo with everything on it. Stickers are dragged with one finger and turned and resized with two; one dropped
/// on the bin goes away. While the pen is out, a finger draws.
@MainActor
struct StudioCanvas<Moving: View, Words: View>: View {
    let image: CGImage
    @Binding var art: Artwork
    @Binding var selected: UUID?
    /// True while a finger draws or moves something.
    @Binding var busy: Bool
    /// The pen in use, or nil when nothing is being drawn.
    let pen: (brush: Brush, ink: Int, width: CGFloat)?
    let editable: Bool
    /// A finger pushes the photo itself to the side: how far, in parts of its width, and where it would end when let go.
    let slid: (CGFloat) -> Void
    let slidEnd: (CGFloat) -> Void
    /// The film, when it is one: it lies over its first picture, under everything that is put on it.
    @ViewBuilder let moving: Moving
    /// The frame of the words of the song, in parts of the picture, and how large they are, for two fingers to take hold of.
    let sung: (area: CGRect, scale: Double)?
    @Binding var wordsChosen: Bool
    let resize: (Double) -> Void
    /// Two fingers, or the one that is left of them, carry the words along: how far, in parts of the picture.
    let carry: (CGSize) -> Void
    /// The words themselves, over everything.
    @ViewBuilder let words: Words
    /// A tap on words that are already chosen opens them for writing.
    let edit: (Sticker) -> Void

    @State private var dragging: UUID?
    @State private var dragStart = CGPoint.zero
    @State private var overBin = false
    @State private var pinchStart: CGFloat?
    /// The angle there was when the fingers really began to turn, and how far they had turned by then.
    @State private var turnStart: (angle: Angle, from: Angle)?
    /// Until the last finger is gone. A gesture that the system breaks off has no end of its own.
    @GestureState private var shaping = false
    @GestureState private var pulling = false
    private enum Held { case sticker(UUID), words }
    /// What two fingers have taken hold of.
    @State private var held: Held?
    /// The same thing until the last finger is gone: the one that is left goes on moving it.
    @State private var carried: Held?
    @State private var drawing = false
    @State private var sliding = false
    /// On its way into the bin.
    @State private var falling: UUID?
    @State private var swallowed = 0
    @State private var binStays = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Image(decorative: image, scale: 1).resizable()
                    .contentShape(Rectangle())
                    .onTapGesture { selected = nil; wordsChosen = false }
                    .gesture(DragGesture(minimumDistance: 14)
                        .updating($pulling) { _, state, _ in state = true }
                        .onChanged { value in
                            guard editable, held == nil, !TwoFingers.joined, sliding || abs(value.translation.width) > abs(value.translation.height) * 1.3 else { return }
                            sliding = true
                            slid(value.translation.width / size.width)
                        }
                        .onEnded { value in
                            if sliding { slidEnd(value.predictedEndTranslation.width / size.width) }
                            sliding = false
                        })
                moving
                StrokesLayer(strokes: art.strokes)
                ForEach(art.stickers) { sticker in
                    face(sticker, size: size)
                }
                .allowsHitTesting(editable && pen == nil)
                if let pen, editable {
                    Color.clear.contentShape(Rectangle()).gesture(draw(pen, size: size))
                }
                words
                if dragging != nil || binStays { bin.transition(.scale(scale: 0.4, anchor: .bottom).combined(with: .opacity)) }
            }
            .animation(.snappy(duration: 0.22), value: dragging != nil || binStays)
            .frame(width: size.width, height: size.height)
            .coordinateSpace(.named("studio"))
            .simultaneousGesture(shape(size), including: editable && pen == nil ? .all : .subviews)
            .background { TwoFingers(enabled: editable && pen == nil, moved: { haul(by: $0, at: $1, size) }, ended: letGo) }
        }
        .onChange(of: drawing || dragging != nil) { _, now in busy = now }
        .onChange(of: selected) { _, now in if now != nil { wordsChosen = false } }
        .onChange(of: wordsChosen) { _, now in if now { selected = nil } }
        .onChange(of: shaping) { _, now in if !now { release() } }
        .onChange(of: pulling) { _, now in
            guard !now else { return }
            // After the end of the gesture, if it had one.
            Task { @MainActor in
                guard !pulling, carried == nil else { return }
                dragging = nil; overBin = false; drawing = false
                if sliding { sliding = false; slidEnd(0) }
            }
        }
        .aspectRatio(CGFloat(image.width) / CGFloat(image.height), contentMode: .fit)
        .sensoryFeedback(.impact(weight: .medium), trigger: overBin) { _, over in over }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Publiczne zdjęcie główne")
    }

    private func face(_ sticker: Sticker, size: CGSize) -> some View {
        let falls = falling == sticker.id
        let gone = overBin && dragging == sticker.id || falls
        return StickerFace(sticker: sticker, unit: size.width, live: true)
            .padding(8)
            .overlay {
                if selected == sticker.id, editable, dragging == nil {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                }
            }
            .contentShape(Rectangle())
            .scaleEffect(gone ? 0.4 : 1)
            .opacity(gone ? 0.6 : 1)
            .animation(.snappy(duration: 0.18), value: gone)
            .scaleEffect(falls ? 0.06 : 1)
            .rotationEffect(sticker.angle + .degrees(falls ? 260 : 0))
            .position(x: falls ? size.width / 2 : sticker.center.x * size.width, y: falls ? size.height - 40 : sticker.center.y * size.height)
            .onTapGesture {
                if selected == sticker.id { edit(sticker) } else { choose(sticker.id) }
            }
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .named("studio"))
                    .updating($pulling) { _, state, _ in state = true }
                    .onChanged { value in
                        guard !TwoFingers.joined else { return }
                        if dragging != sticker.id {
                            dragging = sticker.id
                            dragStart = sticker.center
                            choose(sticker.id)
                        }
                        change(sticker.id) {
                            $0.center = CGPoint(x: min(1, max(0, dragStart.x + value.translation.width / size.width)),
                                                y: min(1, max(0, dragStart.y + value.translation.height / size.height)))
                        }
                        let bin = CGPoint(x: size.width / 2, y: size.height - 40)
                        overBin = hypot(value.location.x - bin.x, value.location.y - bin.y) < 44
                    }
                    .onEnded { _ in
                        guard !TwoFingers.joined else { return }
                        if overBin { drop(sticker.id) }
                        dragging = nil
                        overBin = false
                    }
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: Text("Usuń")) { art.stickers.removeAll { $0.id == sticker.id } }
    }

    /// It spins down into the open bin; the lid shuts over it and the bin hops.
    private func drop(_ id: UUID) {
        selected = nil
        binStays = true
        withAnimation(.easeIn(duration: 0.3)) { falling = id }
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            art.stickers.removeAll { $0.id == id }
            falling = nil
            swallowed += 1
            try? await Task.sleep(for: .milliseconds(650))
            if falling == nil { binStays = false }
        }
    }

    private var bin: some View {
        StudioBin(open: overBin || falling != nil, swallowed: swallowed)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
    }

    /// Two fingers turn and resize what lies under them; where nothing does, or the chosen one does too, the chosen one.
    private func take(at place: CGPoint, _ size: CGSize) -> Held? {
        func far(_ center: CGPoint) -> CGFloat { hypot(center.x * size.width - place.x, center.y * size.height - place.y) }
        let under = art.stickers.filter { far($0.center) < max(48, size.width * 0.22 * $0.scale) }
        let words = sung.map { $0.area.insetBy(dx: -0.04, dy: -0.04).contains(CGPoint(x: place.x / size.width, y: place.y / size.height)) } ?? false
        if wordsChosen, sung != nil, words || under.isEmpty { return .words }
        if let selected, art.stickers.contains(where: { $0.id == selected }), under.contains(where: { $0.id == selected }) || under.isEmpty && !words {
            return .sticker(selected)
        }
        let near = (under.isEmpty && !words ? art.stickers : under).min { far($0.center) < far($1.center) }
        let middle = sung.map { far(CGPoint(x: $0.area.midX, y: $0.area.midY)) } ?? .infinity
        guard let near else { return sung == nil ? nil : .words }
        if words, middle < far(near.center) { return .words }
        if under.isEmpty, !words, middle < far(near.center) { return .words }
        return under.isEmpty && words ? .words : .sticker(near.id)
    }

    /// What two fingers hold goes with them, and with the one that stays when the other is lifted.
    private func haul(by way: CGSize, at place: CGPoint, _ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if carried == nil {
            carried = held ?? dragging.map { .sticker($0) } ?? take(at: place, size)
            if sliding { sliding = false; slidEnd(0) }
        }
        switch carried {
        case .words:
            wordsChosen = true
            carry(CGSize(width: way.width / size.width, height: way.height / size.height))
        case .sticker(let id):
            if dragging != id { dragging = id; choose(id) }
            change(id) {
                $0.center = CGPoint(x: min(1, max(0, $0.center.x + way.width / size.width)), y: min(1, max(0, $0.center.y + way.height / size.height)))
            }
            // Two fingers that make it larger over the bin do not mean to throw it away.
            overBin = !shaping && hypot(place.x - size.width / 2, place.y - (size.height - 40)) < 44
        case nil: break
        }
    }

    private func letGo(_ whole: Bool) {
        if whole, overBin, case .sticker(let id) = carried { drop(id) }
        carried = nil
        dragging = nil
        overBin = false
    }

    private func shape(_ size: CGSize) -> some Gesture {
        SimultaneousGesture(MagnifyGesture(), RotateGesture())
            .updating($shaping) { _, state, _ in state = true }
            .onChanged { value in
                if held == nil {
                    guard let place = value.first?.startLocation ?? value.second?.startLocation else { return }
                    held = carried ?? dragging.map { .sticker($0) } ?? take(at: place, size)
                    // The first finger had begun to push the filter: it goes back.
                    if sliding { sliding = false; slidEnd(0) }
                    switch held {
                    case .sticker(let id): selected = id
                    case .words: wordsChosen = true
                    case nil: break
                    }
                }
                if case .words = held, let sung, let pinch = value.first {
                    let start = pinchStart ?? sung.scale
                    pinchStart = start
                    resize(start * pinch.magnification)
                }
                guard case .sticker(let id) = held, let sticker = art.stickers.first(where: { $0.id == id }) else { return }
                if let pinch = value.first {
                    let start = pinchStart ?? sticker.scale
                    pinchStart = start
                    change(id) { $0.scale = min(4, max(0.35, start * pinch.magnification)) }
                }
                if let turn = value.second?.rotation {
                    // Two fingers never stand quite still: it turns only once they mean it, and rests when it is straight.
                    if turnStart == nil, abs(turn.degrees) > 12 { turnStart = (sticker.angle, turn) }
                    if let start = turnStart {
                        var angle = (start.angle + turn - start.from).degrees
                        let straight = (angle / 90).rounded() * 90
                        if abs(angle - straight) < 5 { angle = straight }
                        change(id) { $0.angle = .degrees(angle) }
                    }
                }
            }
            .onEnded { _ in release() }
    }

    private func release() { pinchStart = nil; turnStart = nil; held = nil }

    private func draw(_ pen: (brush: Brush, ink: Int, width: CGFloat), size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("studio"))
            .updating($pulling) { _, state, _ in state = true }
            .onChanged { value in
                let point = CGPoint(x: value.location.x / size.width, y: value.location.y / size.height)
                guard drawing, !art.strokes.isEmpty else {
                    drawing = true
                    art.strokes.append(PenStroke(brush: pen.brush, ink: pen.ink, width: pen.width, points: [point]))
                    return
                }
                let last = art.strokes[art.strokes.count - 1].points.last ?? point
                if hypot(point.x - last.x, point.y - last.y) > 0.004 {
                    art.strokes[art.strokes.count - 1].points.append(point)
                }
            }
            .onEnded { _ in drawing = false }
    }

    /// The one that is touched comes to the front.
    private func choose(_ id: UUID) {
        selected = id
        guard let index = art.stickers.firstIndex(where: { $0.id == id }), index != art.stickers.count - 1 else { return }
        art.stickers.append(art.stickers.remove(at: index))
    }

    private func change(_ id: UUID, _ edit: (inout Sticker) -> Void) {
        guard let index = art.stickers.firstIndex(where: { $0.id == id }) else { return }
        edit(&art.stickers[index])
    }
}

/// A row of inks to choose from.
struct InkRow: View {
    @Binding var ink: Int

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(Ink.colors.indices, id: \.self) { index in
                    Button { ink = index } label: {
                        Circle().fill(Ink.color(index))
                            .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                            .frame(width: 28, height: 28)
                            .padding(4)
                            .overlay { Circle().strokeBorder(.white, lineWidth: ink == index ? 2 : 0) }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Kolor \(index + 1)")
                    .accessibilityAddTraits(ink == index ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }
}

/// Writing on the photo: the words large in the middle, just as they will look, and the letters, colours and the plate
/// right above the keyboard.
struct TextComposer: View {
    @State var words: String
    @State var lettering: Lettering
    @State var ink: Int
    @State var plate: Bool
    let cancel: () -> Void
    let done: (String, Lettering, Int, Bool) -> Void
    @FocusState private var writing: Bool

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            TextField("Napisz coś…", text: $words, axis: .vertical)
                .font(lettering.font(32))
                .foregroundStyle(plate ? Ink.onPlate(ink) : Ink.color(ink))
                .multilineTextAlignment(.center)
                .lineLimit(1...5)
                .focused($writing)
                .tint(plate ? Ink.onPlate(ink) : .white)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background {
                    if plate {
                        // The field is as wide as the screen lets it be; the plate goes only as far as the words.
                        Text(verbatim: words.isEmpty ? " " : words)
                            .font(lettering.font(32)).multilineTextAlignment(.center).lineLimit(5)
                            .foregroundStyle(.clear)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Ink.color(ink), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                            }
                            .padding(.horizontal, 2)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 560)
                .onChange(of: words) { _, new in if new.count > 160 { words = String(new.prefix(160)) } }
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                // Both ways out are down here, by the keyboard and the thumb.
                HStack(spacing: 8) {
                    Button { lower(); cancel() } label: {
                        Image(systemName: "xmark").font(.subheadline.weight(.bold)).frame(width: 44, height: 38)
                            .background(.white.opacity(0.14), in: Tile())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Anuluj")
                    Button { plate.toggle() } label: {
                        Image(systemName: plate ? "a.square.fill" : "a.square").font(.title3)
                            .frame(width: 40, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tło pod tekstem")
                    .accessibilityAddTraits(plate ? .isSelected : [])
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(Lettering.allCases) { item in
                                Button { lettering = item } label: {
                                    Text(item.title).font(item.font(15))
                                        .foregroundStyle(lettering == item ? .black : .white)
                                        .padding(.horizontal, 13).frame(height: 34)
                                        .background(.white.opacity(lettering == item ? 1 : 0.14), in: Tile())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(lettering == item ? .isSelected : [])
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    Button { finish() } label: {
                        Image(systemName: "checkmark").font(.subheadline.weight(.bold)).frame(width: 48, height: 38)
                            .background(Color.brand, in: Tile())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Gotowe")
                }
                .padding(.horizontal, 16)
                InkRow(ink: $ink)
            }
            .frame(maxWidth: 620)
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.07).opacity(0.97).ignoresSafeArea().onTapGesture { finish() })
        .foregroundStyle(.white).tint(.white)
        .onAppear { writing = true }
    }

    /// The keyboard goes with the first touch. Left to itself it stays until the page has faded away.
    private func lower() {
        writing = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func finish() {
        lower()
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { cancel() } else { done(text, lettering, ink, plate) }
    }
}
