import SwiftUI

private enum EditStep: Int, CaseIterable {
    case look, finish, caption

    var title: LocalizedStringKey {
        switch self {
        case .look: "Filtr"
        case .finish: "Dopracuj"
        case .caption: "Opis"
        }
    }
}

/// Full-screen, one step at a time: filter, finishing touches, caption. The bar is the system one.
@MainActor
struct PhotoEditor: View {
    private let shot: CapturedShot
    private let cancel: () -> Void
    private let commit: @MainActor (PhotoAdjustments, String, Person?) async throws -> Void

    @EnvironmentObject private var store: SocialStore
    /// The friend asked to add their photo of the same moment.
    @State private var partner: Person?

    @State private var adjustments: PhotoAdjustments
    @State private var caption: String
    @State private var preview: CGImage?
    @State private var step = EditStep.look
    @State private var isSaving = false
    @State private var error: String?
    @State private var writing = false
    @State private var playing = false

    init(shot: CapturedShot, retake: @escaping () -> Void,
         publish: @escaping @MainActor (Data, String, Person?) async throws -> Void) {
        self.shot = shot
        cancel = retake
        _caption = State(initialValue: "")
        _adjustments = State(initialValue: PhotoAdjustments())
        commit = { settings, text, partner in
            try await publish(try await PhotoProcessor.shared.encode(shot.photo, settings: settings), text, partner)
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let wide = proxy.size.width > proxy.size.height * 1.1
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    mainImage
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(wide ? 12 : 8)
                    panel
                        .frame(maxWidth: wide ? min(360, proxy.size.width * 0.4) : .infinity)
                        .frame(maxHeight: wide ? .infinity : nil, alignment: .top)
                        .background(Color(white: 0.07))
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step == .look {
                        Button("Powtórz", action: cancel)
                    } else {
                        Button { go(-1) } label: { Label("Wstecz", systemImage: "chevron.left") }
                    }
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(step.title).font(.headline)
                        Text("Krok \(step.rawValue + 1) z \(EditStep.allCases.count)")
                            .font(.caption2).foregroundStyle(.white.opacity(0.6))
                    }
                    .accessibilityElement(children: .combine)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if step == .caption {
                        Button(action: save) {
                            if isSaving { ProgressView() }
                            else { Text("Opublikuj").fontWeight(.semibold) }
                        }
                        .disabled(isSaving)
                    } else {
                        Button { go(1) } label: { Text("Dalej").fontWeight(.semibold) }
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .preferredColorScheme(.dark)
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .task(id: adjustments) {
            if adjustments == PhotoAdjustments() {
                preview = nil
                return
            }
            let image = await PhotoProcessor.shared.preview(shot.photo, settings: adjustments)
            if !Task.isCancelled { preview = image }
        }
        .alert("Nie udało się zapisać zmian", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private func go(_ delta: Int) {
        writing = false
        if let next = EditStep(rawValue: step.rawValue + delta) {
            withAnimation(.snappy) { step = next }
        }
    }

    private var mainImage: some View {
        Image(decorative: preview ?? shot.photo, scale: 1)
            .resizable()
            .scaledToFit()
            .overlay {
                if playing { LivePlayer(source: .local(shot.live)) { playing = false } }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityLabel("Publiczne zdjęcie główne")
            .onTapGesture { writing = false }
            .onLongPressGesture(minimumDuration: 0.28) { playing = true }
            .overlay(alignment: .bottomLeading) {
                if !playing {
                    Button { playing = true } label: {
                        Label("Live", systemImage: "livephoto").font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12).frame(minHeight: 34)
                            .background(.black.opacity(0.5), in: Capsule())
                            .padding(10)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Odtwórz moment")
                }
            }
    }

    @ViewBuilder private var panel: some View {
        VStack(spacing: 12) {
            switch step {
            case .look: looks
            case .finish: finishing
            case .caption: captionStep
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 10)
        .animation(.snappy, value: step)
    }

    private var looks: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(FilmLook.allCases, id: \.self) { look in
                    LookButton(look: look, original: shot.photo, selected: adjustments.look == look) {
                        adjustments.look = look
                    }
                    .frame(width: 76)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private var finishing: some View {
        VStack(spacing: 14) {
            level("Winieta", "circle.dashed", \.vignette)
            level("Poświata", "sparkles", \.glow)
            level("Ziarno", "circle.grid.3x3", \.grain)
            VStack(alignment: .leading, spacing: 6) {
                Label("Temperatura", systemImage: "thermometer.medium").font(.subheadline)
                Picker("Temperatura", selection: Binding(
                    get: { adjustments.warmth },
                    set: { adjustments.warmth = $0 }
                )) {
                    Text("Chłodno").tag(-1)
                    Text("Neutralnie").tag(0)
                    Text("Ciepło").tag(1)
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(.horizontal, 16)
    }

    private func level(_ title: LocalizedStringKey, _ icon: String,
                       _ path: WritableKeyPath<PhotoAdjustments, Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.subheadline)
            Picker(title, selection: Binding(
                get: { adjustments[keyPath: path] },
                set: { adjustments[keyPath: path] = $0 }
            )) {
                Text("Wył.").tag(0)
                Text("Lekko").tag(1)
                Text("Mocno").tag(2)
            }
            .pickerStyle(.segmented)
        }
    }

    private var captionStep: some View {
        VStack(spacing: 14) {
            HStack(alignment: .bottom, spacing: 8) {
                MentionButton(text: $caption).padding(.bottom, 4)
                TagButton(text: $caption).padding(.bottom, 4)
                TagField(placeholder: "Dodaj opis…", text: $caption, focused: $writing)
                    .padding(.horizontal, 14).padding(.vertical, 2)
                    .liquidGlass(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            MentionSuggestions(text: $caption)
            TagSuggestions(text: $caption)
            if !writing {
                sharedMoment
                Label("Chwila sprzed i po zdjęciu publikuje się razem z nim, bez dźwięku. Widzą ją tylko znajomi.",
                      systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.65))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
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
        guard !isSaving else { return }
        writing = false
        isSaving = true
        Task {
            do {
                try await commit(adjustments, caption.trimmingCharacters(in: .whitespacesAndNewlines), partner)
            } catch {
                isSaving = false
                self.error = error.localizedDescription
            }
        }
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
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(.white.opacity(selected ? 1 : 0), lineWidth: 1.5)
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
