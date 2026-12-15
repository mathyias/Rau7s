import SwiftUI
import CoreImage

private enum FilmLook: String, CaseIterable {
    case original = "Naturalny"
    case chrome = "Chrom"
    case instant = "Retro"
    case noir = "Noir"

    var filter: String? {
        switch self {
        case .original: return nil
        case .chrome: return "CIPhotoEffectChrome"
        case .instant: return "CIPhotoEffectInstant"
        case .noir: return "CIPhotoEffectNoir"
        }
    }
}

private struct Adjustments: Equatable {
    var look = FilmLook.original
    var contrast = 1.0

    func apply(to frame: CGImage) -> CIImage {
        var image = CIImage(cgImage: frame)
        if let filter = look.filter { image = image.applyingFilter(filter) }
        if contrast != 1 {
            image = image.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: contrast])
        }
        return image
    }
}

private actor PhotoProcessor {
    private let context = CIContext(options: [.cacheIntermediates: false])

    func preview(_ frame: CGImage, settings: Adjustments) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let image = settings.apply(to: frame)
        return context.createCGImage(image, from: image.extent)
    }

    func encode(_ frames: [CGImage], settings: Adjustments) throws -> (main: Data, film: [Data]) {
        let color = CGColorSpaceCreateDeviceRGB()
        func jpeg(_ image: CIImage) throws -> Data {
            guard let data = context.jpegRepresentation(of: image, colorSpace: color, options: [:]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            return data
        }
        // Never derive film data from the public render, even for its middle frame.
        let film = try frames.map { try jpeg(CIImage(cgImage: $0)) }
        let main = try settings == Adjustments() ? film[2] : jpeg(settings.apply(to: frames[2]))
        return (main, film)
    }
}

@MainActor
struct PhotoEditor: View {
    let frames: [CGImage]
    let retake: () -> Void
    let publish: (Data, [Data], String) throws -> Void

    @State private var processor = PhotoProcessor()
    @State private var adjustments = Adjustments()
    @State private var preview: CGImage?
    @State private var caption = ""
    @State private var isSaving = false
    @State private var error: String?
    @FocusState private var writing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: retake) {
                    Label("Powtórz", systemImage: "chevron.left")
                }
                .buttonStyle(.plain)
                Spacer()
                Button(action: save) {
                    Group {
                        if isSaving {
                            ProgressView().tint(Color.ink)
                        } else {
                            Text("Opublikuj")
                        }
                    }
                    .frame(minWidth: 96, minHeight: 44)
                    .padding(.horizontal, 12)
                    .foregroundStyle(Color.ink)
                    .background(Color.lime, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .font(.system(.subheadline, design: .rounded, weight: .bold))
            .padding(.vertical, 10)
            ScrollView {
                VStack(spacing: 18) {
                    Image(decorative: preview ?? frames[2], scale: 1)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 375)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .overlay(alignment: .bottomLeading) {
                            Label("Publiczne", systemImage: "globe")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Color.ink.opacity(0.7), in: Capsule())
                                .padding(12)
                        }
                        .onTapGesture { writing = false }
                    adjustmentControls
                    TextField("Dodaj opis…", text: $caption, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($writing)
                        .padding(14)
                        .background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
                    originals
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.horizontal, 20)
        .disabled(isSaving)
        .task(id: adjustments) {
            let image = await processor.preview(frames[2], settings: adjustments)
            if !Task.isCancelled { preview = image }
        }
        .alert("Nie udało się opublikować", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    private var adjustmentControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(FilmLook.allCases, id: \.self) { look in
                    let selected = adjustments.look == look
                    Button { adjustments.look = look } label: {
                        Text(look.rawValue)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1).minimumScaleFactor(0.76)
                            .foregroundStyle(selected ? Color.ink : Color.paper)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(selected ? Color.paper : Color.panel, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            HStack(spacing: 12) {
                Label("Kontrast", systemImage: "circle.lefthalf.filled")
                    .font(.subheadline)
                Slider(value: $adjustments.contrast, in: 0.6...1.4, step: 0.01)
                    .accessibilityLabel("Kontrast")
                Button {
                    adjustments.contrast = 1
                } label: {
                    Text("\(Int((adjustments.contrast * 100).rounded()))%")
                        .font(.system(.footnote, design: .monospaced))
                        .frame(minWidth: 44, minHeight: 40)
                }
                .accessibilityHint("Przywróć domyślny kontrast")
            }
        }
    }

    private var originals: some View {
        VStack(spacing: 10) {
            HStack {
                Text("RAULS").font(.system(.subheadline, design: .rounded, weight: .bold))
                Spacer()
                Label("Tylko znajomi", systemImage: "lock.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.lime)
            }
            HStack(spacing: 5) {
                ForEach(frames.indices, id: \.self) { index in
                    VStack(spacing: 5) {
                        Image(decorative: frames[index], scale: 1)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        Text(["−2", "−1", "0", "+1", "+2"][index])
                            .font(.system(.caption2, design: .monospaced, weight: .medium))
                    }
                }
            }
            Text("Te kadry pozostaną bez zmian.")
                .font(.footnote)
                .foregroundStyle(Color.paper.opacity(0.7))
        }
        .padding(14)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 18))
    }

    private func save() {
        guard !isSaving else { return }
        writing = false
        isSaving = true
        Task {
            do {
                let images = try await processor.encode(frames, settings: adjustments)
                try publish(images.main, images.film, caption.trimmingCharacters(in: .whitespacesAndNewlines))
            } catch {
                isSaving = false
                self.error = error.localizedDescription
            }
        }
    }
}
