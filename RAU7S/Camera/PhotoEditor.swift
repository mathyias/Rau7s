import SwiftUI

@MainActor
struct EditPostView: View {
    let main: URL
    let film: [URL]
    let caption: String
    let onSave: @MainActor (_ replacement: Data?, _ caption: String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var shot: ExistingShot?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let shot {
                PhotoEditor(shot: shot, caption: caption, cancel: { dismiss() }) { image, text in
                    try await onSave(image, text)
                    dismiss()
                }
            } else {
                VStack(spacing: 18) {
                    if failed {
                        Image(systemName: "photo.badge.exclamationmark").font(.largeTitle)
                        Text("Nie udało się otworzyć tego ujęcia.").multilineTextAlignment(.center)
                        Button("Spróbuj ponownie") { attempt += 1 }.buttonStyle(PrimaryButton())
                    } else {
                        ProgressView().tint(.white)
                    }
                    Button("Anuluj") { dismiss() }
                }
                .padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .tint(.white)
        .preferredColorScheme(.dark)
        .task(id: attempt) {
            guard shot == nil else { return }
            failed = false
            do {
                let loaded = try await PhotoProcessor.shared.load(main: main, film: film)
                if !Task.isCancelled { shot = loaded }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

@MainActor
struct PhotoEditor: View {
    private let frames: [CGImage]
    private let published: CGImage?
    private let cancel: () -> Void
    private let commit: @MainActor (PhotoAdjustments, String) async throws -> Void

    @State private var adjustments: PhotoAdjustments
    @State private var caption: String
    @State private var preview: CGImage?
    @State private var isSaving = false
    @State private var error: String?
    @FocusState private var writing: Bool

    init(frames: [CGImage], retake: @escaping () -> Void,
         publish: @escaping @MainActor (Data, [Data], String) async throws -> Void) {
        self.frames = frames
        published = nil
        cancel = retake
        _caption = State(initialValue: "")
        _adjustments = State(initialValue: PhotoAdjustments())
        commit = { settings, text in
            let images = try await PhotoProcessor.shared.encode(frames, settings: settings)
            try await publish(images.main, images.film, text)
        }
    }

    fileprivate init(shot: ExistingShot, caption: String, cancel: @escaping () -> Void,
                     save: @escaping @MainActor (Data?, String) async throws -> Void) {
        frames = shot.frames
        published = shot.published
        self.cancel = cancel
        _caption = State(initialValue: caption)
        _adjustments = State(initialValue: PhotoAdjustments(look: .published))
        commit = { settings, text in
            let image = try await PhotoProcessor.shared.replacement(for: shot, settings: settings)
            try await save(image, text)
        }
    }

    private var isEditing: Bool { published != nil }

    var body: some View {
        GeometryReader { outer in
            let side = prefersTrailingControls(outer.safeAreaInsets, size: outer.size)
            let inset = outer.safeAreaInsets.trailing
            let center = inset >= 40 ? outer.size.width + inset / 2 : outer.size.width - 40
            ZStack {
                content(side: side)
                    .padding(.top, outer.safeAreaInsets.top < 8 ? 18 : 0)
                if side {
                    actionColumn
                        .frame(width: 72)
                        .position(x: center, y: outer.size.height - 110)
                }
            }
        }
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .task(id: adjustments) {
            if adjustments.look == .published || adjustments == PhotoAdjustments() {
                preview = nil
                return
            }
            let image = await PhotoProcessor.shared.preview(frames[2], settings: adjustments)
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

    private func content(side: Bool) -> some View {
        VStack(spacing: 8) {
            if !side { header }
            GeometryReader { proxy in
                let size = proxy.size
                if size.width >= 660 || (size.width >= 490 && size.height < 415) {
                    HStack(spacing: 24) {
                        mainImage
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        ScrollView {
                            tools.frame(minHeight: size.height)
                        }
                        .frame(width: min(440, max(276, size.width * 0.44)))
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 20) {
                            mainImage.frame(maxHeight: min(490, max(240, size.height * 0.54)))
                            tools
                        }
                        .frame(maxWidth: 480)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.leading, 16)
        .padding(.trailing, 16)
        .frame(maxWidth: 1090)
    }

    private var actionColumn: some View {
        VStack(spacing: 14) {
            Menu {
                Button(action: cancel) {
                    Label(isEditing ? "Anuluj" : "Powtórz zdjęcie",
                          systemImage: isEditing ? "xmark" : "arrow.counterclockwise")
                }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold))
                    .frame(width: 52, height: 52)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.hairline))
            }
            .accessibilityLabel("Więcej")
            Button(action: save) {
                Group {
                    if isSaving {
                        ProgressView().tint(.black)
                            .accessibilityLabel(isEditing ? "Zapisywanie zmian" : "Publikowanie zdjęcia")
                    } else {
                        Image(systemName: isEditing ? "checkmark" : "arrow.up").font(.title3.weight(.bold))
                            .accessibilityLabel(isEditing ? "Zapisz" : "Opublikuj")
                    }
                }
                .frame(width: 64, height: 64)
                .foregroundStyle(.black)
                .background(.white, in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Spacer()
            Menu {
                Button(action: cancel) {
                    Label(isEditing ? "Anuluj" : "Powtórz zdjęcie",
                          systemImage: isEditing ? "xmark" : "arrow.counterclockwise")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .accessibilityLabel("Więcej")
            Button(action: save) {
                Group {
                    if isSaving {
                        ProgressView().tint(.black)
                            .accessibilityLabel(isEditing ? "Zapisywanie zmian" : "Publikowanie zdjęcia")
                    } else {
                        Text(isEditing ? "Zapisz" : "Opublikuj").fontWeight(.semibold)
                    }
                }
                .padding(.horizontal, 19)
                .frame(minHeight: 42)
                .foregroundStyle(.black)
                .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .font(.subheadline)
        .padding(.vertical, 6)
    }

    private var mainImage: some View {
        let photo = adjustments.look == .published ? published : preview
        return Image(decorative: photo ?? frames[2], scale: 1)
            .resizable()
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityLabel("Publiczne zdjęcie główne")
            .onTapGesture { writing = false }
    }

    private var tools: some View {
        VStack(spacing: 16) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    ForEach(FilmLook.allCases, id: \.self) { look in
                        if look != .published || isEditing {
                            LookButton(look: look,
                                       original: look == .published ? published ?? frames[2] : frames[2],
                                       selected: adjustments.look == look) {
                                if look == .published {
                                    adjustments.contrast = 1
                                    adjustments.brightness = 0
                                    adjustments.saturation = 1
                                }
                                adjustments.look = look
                            }
                        }
                    }
                }
                adjustmentSliders
                if isEditing {
                    Text("Filtry i kontrast są nakładane na oryginał.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            TextField("Dodaj opis…", text: $caption, axis: .vertical)
                .lineLimit(1...4)
                .focused($writing)
                .padding(14)
                .background(Color(white: 0.105), in: RoundedRectangle(cornerRadius: 14))
            Divider().overlay(.white.opacity(0.12))
            originals
        }
        .padding(.vertical, 8)
    }

    private var adjustmentSliders: some View {
        VStack(spacing: 2) {
            adjustment("sun.max", "Jasność", \.brightness, -0.3...0.3, neutral: 0)
            adjustment("circle.lefthalf.filled", "Kontrast", \.contrast, 0.6...1.4, neutral: 1)
            adjustment("drop", "Nasycenie", \.saturation, 0...2, neutral: 1)
        }
    }

    private func adjustment(_ icon: String, _ title: String, _ path: WritableKeyPath<PhotoAdjustments, Double>,
                            _ range: ClosedRange<Double>, neutral: Double) -> some View {
        let value = Binding<Double>(
            get: { adjustments[keyPath: path] },
            set: { newValue in
                if adjustments.look == .published { adjustments.look = .original }
                adjustments[keyPath: path] = newValue
            }
        )
        let shown = Int(((value.wrappedValue - (neutral == 0 ? 0 : neutral)) * 100).rounded())
        return HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 22).accessibilityHidden(true)
            Text(title).font(.subheadline).frame(width: 84, alignment: .leading)
            Slider(value: value, in: range, step: 0.01)
                .accessibilityLabel(title)
            Button { value.wrappedValue = neutral } label: {
                Text(shown > 0 ? "+\(shown)" : "\(shown)")
                    .font(.footnote.monospacedDigit())
                    .frame(minWidth: 40, minHeight: 44)
            }
            .accessibilityLabel("\(title) \(shown)")
            .accessibilityHint("Przywróć domyślną wartość")
        }
    }

    private var originals: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Przed i po").font(.subheadline.weight(.semibold))
                Spacer()
                Label(isEditing ? "Bez zmian" : "Dla znajomych", systemImage: isEditing ? "checkmark" : "lock")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
            HStack(spacing: 8) {
                ForEach([-2, -1, 1, 2], id: \.self) { offset in
                    VStack(spacing: 6) {
                        Image(decorative: frames[2 + offset], scale: 1)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text(offset < 0 ? "−\(-offset)" : "+\(offset)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
        }
        .padding(.bottom, 12)
    }

    private func save() {
        guard !isSaving else { return }
        writing = false
        isSaving = true
        Task {
            do {
                try await commit(adjustments, caption.trimmingCharacters(in: .whitespacesAndNewlines))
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
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        Image(decorative: thumbnail ?? original, scale: 1)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(.white.opacity(selected ? 1 : 0), lineWidth: 1.5)
                    }
                Text(look.rawValue)
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.67))
            }
            .frame(maxWidth: .infinity)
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
