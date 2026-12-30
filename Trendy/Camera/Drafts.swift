import ImageIO
import SwiftUI
import UIKit

/// A post that was being made when the app went away, with everything on it. It lies in a folder on this phone only.
struct Draft: Codable, Identifiable, Equatable {
    struct Film: Codable, Equatable {
        let length: Double
        let sound: Bool
    }

    var id: UUID
    var saved = Date()
    var film: Film?
    var imported = false
    var adjustments = PhotoAdjustments()
    var art = Artwork()
    var music: PostMusic?
    var caption = ""
    var place: String?
    var effect: PhotoEffect?
    var keepsSound = true
    var dropping = false
    /// The post it answers.
    var challenge: String?
}

@MainActor
final class Drafts: ObservableObject {
    static let shared = Drafts()
    @Published private(set) var list: [Draft] = []
    private var folder: URL?
    private static let most = 30

    /// Those of the account that is signed in.
    func open(_ person: Person) {
        let name = String(person.id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" })
        guard !name.isEmpty, let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                                     appropriateFor: nil, create: true) else { return }
        let folder = base.appendingPathComponent("drafts/\(name)", isDirectory: true)
        self.folder = folder
        let places = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        list = places.compactMap { place in
            guard let data = try? Data(contentsOf: place.appendingPathComponent("draft.json")) else { return nil }
            return try? JSONDecoder().decode(Draft.self, from: data)
        }
        .sorted { $0.saved > $1.saved }
    }

    /// At once and in full: the system may end the app right after this.
    func keep(_ draft: Draft, shot: CapturedShot) {
        guard let place = place(draft.id) else { return }
        let files = FileManager.default
        do {
            try files.createDirectory(at: place, withIntermediateDirectories: true)
            let photo = place.appendingPathComponent("photo.jpg")
            if !files.fileExists(atPath: photo.path) {
                guard let data = UIImage(cgImage: shot.photo).jpegData(compressionQuality: 0.95) else { return }
                try data.write(to: photo, options: .atomic)
            }
            let film = place.appendingPathComponent("film.mp4")
            if let taken = shot.film, !files.fileExists(atPath: film.path) { try files.copyItem(at: taken.url, to: film) }
            try JSONEncoder().encode(draft).write(to: place.appendingPathComponent("draft.json"), options: .atomic)
        } catch { return }
        list.removeAll { $0.id == draft.id }
        list.insert(draft, at: 0)
        for old in list.dropFirst(Self.most) { remove(old.id) }
    }

    func remove(_ id: UUID) {
        if let place = place(id) { try? FileManager.default.removeItem(at: place) }
        if list.contains(where: { $0.id == id }) { list.removeAll { $0.id == id } }
    }

    /// The account is gone, and with it everything it left here.
    func wipe(_ id: String) {
        open(Person(rawValue: id))
        if let folder { try? FileManager.default.removeItem(at: folder) }
        list = []
    }

    /// The film is copied out: the studio does with it what it does with one from the camera.
    func shot(_ draft: Draft) -> CapturedShot? {
        guard let place = place(draft.id), let photo = Self.read(place.appendingPathComponent("photo.jpg"), nil) else { return nil }
        guard let film = draft.film else { return CapturedShot(photo: photo, film: nil, imported: draft.imported) }
        let url = FilmFile.newURL()
        guard (try? FileManager.default.copyItem(at: place.appendingPathComponent("film.mp4"), to: url)) != nil else { return nil }
        return CapturedShot(photo: photo, film: FilmFile(url: url, length: film.length, sound: film.sound), imported: draft.imported)
    }

    func picture(_ draft: Draft) async -> CGImage? {
        guard let url = place(draft.id)?.appendingPathComponent("photo.jpg") else { return nil }
        return await Task.detached { Self.read(url, 360) }.value
    }

    private func place(_ id: UUID) -> URL? { folder?.appendingPathComponent(id.uuidString, isDirectory: true) }

    nonisolated private static func read(_ url: URL, _ side: Int?) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        guard let side else { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                               kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary)
    }
}

/// The folder with them.
struct DraftList: View {
    @ObservedObject private var clock = ClockColumn.shared
    @ObservedObject private var drafts = Drafts.shared
    @Environment(\.dismiss) private var dismiss
    @State private var leaving: Draft?
    let open: (Draft) -> Void

    var body: some View {
        VStack(spacing: 10) {
            SheetHead(title: Text("Kopie robocze"), symbol: "xmark", label: "Zamknij") { dismiss() }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                    ForEach(drafts.list) { draft in
                        DraftTile(draft: draft) { open(draft); dismiss() } remove: { leaving = draft }
                    }
                }
                .padding(.horizontal, 16)
                Text(drafts.list.isEmpty ? "Nie masz teraz żadnych kopii." : "Kopie są tylko na tym telefonie.")
                    .font(.caption).foregroundStyle(.white.opacity(0.55)).padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(.white).tint(.white)
        .presentationDetents([OptionSheet.tall])
        .optionSheet(.dark)
        .choice("Usunąć tę kopię?", message: "Zdjęcie albo film i cała edycja znikną.",
                isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } })) {
            if let draft = leaving { Choice("Usuń", "trash", .destructive) { drafts.remove(draft.id) } }
        }
    }
}

private struct DraftTile: View {
    let draft: Draft
    let open: () -> Void
    let remove: () -> Void
    @State private var picture: CGImage?

    var body: some View {
        Button(action: open) {
            Color.white.opacity(0.08).aspectRatio(0.8, contentMode: .fit)
                .overlay { if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFill() } }
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 5) {
                        if draft.film != nil { Image(systemName: "video.fill") }
                        Text(draft.saved, format: .dateTime.day().month(.abbreviated).hour().minute())
                    }
                    .font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(.black.opacity(0.55), in: Capsule()).padding(6)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(draft.film == nil ? LocalizedStringKey("Zdjęcie") : LocalizedStringKey("Film"))
        .accessibilityValue(Text(draft.saved, format: .dateTime.day().month().hour().minute()))
        .overlay(alignment: .topTrailing) {
            Button(action: remove) {
                Image(systemName: "xmark").font(.caption2.weight(.semibold)).frame(width: 26, height: 26)
                    .background(.black.opacity(0.55), in: Circle()).frame(width: 40, height: 40).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Usuń")
        }
        .task { picture = await Drafts.shared.picture(draft) }
    }
}
