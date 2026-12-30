import SwiftUI
import UIKit

/// The sign of an account that we have checked, or of our own. It takes its size from the font it stands in.
struct VerifiedMark: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person

    var body: some View {
        if let kind = store.verified(person) {
            Image(systemName: "checkmark.square.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.brand)
                .imageScale(.small)
                .accessibilityLabel(kind == "official" ? Text("Oficjalne konto Trendy") : Text("Zweryfikowane konto"))
        }
    }
}

/// The nick of a person, or the name, with the sign beside it.
struct PersonText: View {
    @EnvironmentObject private var store: SocialStore
    let person: Person
    var name = false

    var body: some View {
        HStack(spacing: 4) {
            Text(name ? store.name(person) : store.nick(person))
            VerifiedMark(person: person)
        }
    }
}

/// Asking for the sign, and what has become of it. It is a part of Trendy+: that works at once, the sign after we have looked.
struct VerificationPage: View {
    @EnvironmentObject private var store: SocialStore
    @ObservedObject private var plus = TrendyPlus.shared
    @State private var state: AccountServer.Verification?
    @State private var kind = "person"
    @State private var link = ""
    @State private var second = ""
    @State private var live: UIImage?
    @State private var taking = false
    @State private var about = ""
    @State private var sending = false
    @State private var copied = false
    @State private var trouble: String?

    private var badge: String? {
        #if DEBUG
        if ScreenTour.screen == "verify-mine" { return "official" }
        if ScreenTour.screen == "verify-have" { return "yes" }
        #endif
        return store.verified(store.viewer)
    }
    private var address: URL? { place(link) }
    private var other: URL? { place(second) }
    private func place(_ typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace),
              let url = URL(string: text.contains("://") ? text : "https://" + text),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host()?.contains(".") == true else { return nil }
        return url
    }
    private func site(_ url: URL?) -> String? { url?.host()?.lowercased().replacingOccurrences(of: "www.", with: "", options: .anchored) }
    private var valid: Bool {
        address != nil && other != nil && site(address) != site(other) && (kind == "brand" || live != nil)
            && about.trimmingCharacters(in: .whitespacesAndNewlines).count >= 20
    }
    private var waiting: Date? { state?.again.map { Date(timeIntervalSince1970: $0 / 1000) } }
    private var asking: Bool { allowed && state?.ready == true }
    /// Everything but what the account itself still lacks.
    private var allowed: Bool {
        guard badge == nil, let state, state.open, waiting == nil, ["new", "refused"].contains(state.status) else { return false }
        return state.plus || !state.paid
    }

    var body: some View {
        if badge != nil {
            MiddlePage { mine }.settingsPage("Weryfikacja")
        } else {
            asked
        }
    }

    /// The account has its sign: what it means, and nothing left to do.
    private var mine: some View {
        VStack(spacing: 28) {
            VStack(spacing: 14) {
                Avatar(person: store.viewer, size: 104)
                HStack(spacing: 8) {
                    Text(store.name(store.viewer))
                    Image(systemName: "checkmark.square.fill").symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.brand).imageScale(.small).accessibilityHidden(true)
                }
                .font(.heading(22)).lineLimit(1).minimumScaleFactor(0.6)
                Text(badge == "official" ? "To oficjalne konto Trendy." : "Twoje konto jest zweryfikowane.")
                    .font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center)
            }
            PointList {
                PointRow(sign: "eye", title: "Widać go wszędzie", words: "Stoi przy Twoim nicku w całej apce.")
                if badge == "official" {
                    PointRow(sign: "lock", title: "Tylko dla nas", words: "Oficjalny znaczek mają wyłącznie konta naszego zespołu.")
                } else {
                    PointRow(sign: "lock", title: "Chroni nazwę i nick", words: "Żeby je zmienić, napisz do wsparcia.")
                }
            }
        }
    }

    private var asked: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Avatar(person: store.viewer, size: 76)
                    HStack(spacing: 6) {
                        Text(store.name(store.viewer))
                        // As it will look; it stands for real beside the name only once it has been given.
                        Image(systemName: "checkmark.square.fill").symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.textSecondary.opacity(0.45))
                            .imageScale(.small).accessibilityHidden(true)
                    }
                    .font(.heading(20)).lineLimit(1).minimumScaleFactor(0.7)
                    if let words { Text(words).font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center) }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if state == nil, trouble == nil {
                HStack { Spacer(); TrendyLoader(); Spacer() }.listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            if badge == nil, let state, state.paid, !state.plus, state.status != "open" {
                Section {
                    if plus.offered || plus.active {
                        NavigationLink { PlusPage().backTile() } label: { Label("Zobacz Trendy+", systemImage: "plus").font(.body.weight(.semibold)) }
                    }
                } footer: {
                    Text("Znaczek jest częścią Trendy+. Po zakupie wrócisz tutaj i poprosisz o sprawdzenie konta.").foregroundStyle(Color.textSecondary)
                }
                .listRowBackground(Color.surface)
            }
            if badge == nil, let state, state.status == "refused", let note = state.note {
                Section {
                    Text(verbatim: note)
                } header: {
                    Text("Dlaczego nie tym razem").foregroundStyle(Color.textSecondary)
                } footer: {
                    if let waiting { Text("Poprosisz znowu od \(waiting.formatted(date: .long, time: .omitted)).").foregroundStyle(Color.textSecondary) }
                }
                .listRowBackground(Color.surface)
            }
            if allowed, let state, !state.ready { needs(state) }
            if asking, let state { questions(state) }
        }
        .settingsPage("Weryfikacja") {
            if sending { RailBusy() } else if asking {
                Button(action: send) { RailLabel("Wyślij", "paperplane.fill") }.disabled(!valid)
            }
        }
        .notice("Weryfikacja", $trouble)
        .task { await load() }
        .fullScreenCover(isPresented: $taking) { LivePhotoCamera { live = $0 }.ignoresSafeArea() }
        .onChange(of: plus.active) { Task { await load() } }
    }

    private var words: LocalizedStringKey? {
        guard let state else { return nil }
        switch state.status {
        case "open": return "Sprawdzamy Twoje konto. Damy znać powiadomieniem."
        case "approved": return "Konto jest sprawdzone. Znaczek wróci razem z Trendy+."
        default: return state.open ? "Znaczek mówi innym, że to naprawdę Ty. Najpierw sprawdzamy konto, więc nie dostaje go każdy." : "Teraz nie przyjmujemy próśb o znaczek."
        }
    }

    @ViewBuilder private func questions(_ state: AccountServer.Verification) -> some View {
        Section(header: Text("Kim jesteś").foregroundStyle(Color.textSecondary)) {
            Picker("Kim jesteś", selection: $kind) {
                Text("Osoba").tag("person")
                Text("Twórca").tag("creator")
                Text("Marka").tag("brand")
            }
            .pickerStyle(.segmented).labelsHidden()
        }
        .listRowBackground(Color.clear)
        .disabled(sending)
        Section {
            TextField("Link", text: $link, prompt: Text("Twoja strona lub profil w innej apce").foregroundStyle(Color.textHint))
                .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("Drugi link", text: $second, prompt: Text("Drugie miejsce, np. artykuł lub kanał").foregroundStyle(Color.textHint))
                .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("O Tobie", text: $about, prompt: Text("Kim jesteś i skąd ludzie Cię znają").foregroundStyle(Color.textHint), axis: .vertical).lineLimit(2...6)
                .onChange(of: about) { _, value in if value.count > 500 { about = String(value.prefix(500)) } }
        } footer: {
            Text("Podaj dwa różne miejsca poza Trendy, które mówią o Tobie.").foregroundStyle(Color.textSecondary)
        }
        .listRowBackground(Color.surface)
        .disabled(sending)
        Section {
            Button {
                UIPasteboard.general.string = state.proof
                copied = true
            } label: {
                HStack {
                    Text(verbatim: state.proof).font(.title3.weight(.semibold).monospaced()).foregroundStyle(Color.textPrimary)
                    Spacer()
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").foregroundStyle(Color.brand)
                }
            }
            .accessibilityLabel("Skopiuj kod \(state.proof)")
        } footer: {
            Text("Wstaw ten kod na jednej z tych stron, np. w opisie profilu. Tak sprawdzimy, że należy do Ciebie. Po naszej odpowiedzi możesz go usunąć.").foregroundStyle(Color.textSecondary)
        }
        .listRowBackground(Color.surface)
        if kind != "brand" {
            Section {
                Button { taking = true } label: {
                    HStack(spacing: 14) {
                        if let live {
                            Image(uiImage: live).resizable().scaledToFill().frame(width: 54, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        } else {
                            Image(systemName: "person.crop.rectangle").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.brand).frame(width: 30)
                        }
                        Text(live == nil ? "Zrób zdjęcie z kodem" : "Zrób jeszcze raz").font(.body.weight(.semibold)).foregroundStyle(Color.textPrimary)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 34)
                }
                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
            } footer: {
                Text("Napisz kod na kartce i trzymaj ją przy twarzy. Zdjęcie zobaczy tylko nasz zespół i skasujemy je po decyzji. O dokument tożsamości nigdy nie prosimy.").foregroundStyle(Color.textSecondary)
            }
            .listRowBackground(Color.surface)
            .disabled(sending)
        }
    }

    /// What the account still lacks, each thing with its mark.
    private func needs(_ state: AccountServer.Verification) -> some View {
        Section {
            ForEach(state.needs) { need in
                HStack(spacing: 12) {
                    Image(systemName: need.ok ? "checkmark.circle.fill" : "circle").font(.system(size: 20, weight: .medium))
                        .foregroundStyle(need.ok ? Color.brand : Color.textSecondary)
                        .accessibilityLabel(need.ok ? Text("Spełnione") : Text("Jeszcze nie"))
                    Text(Self.need(need.id)).foregroundStyle(need.ok ? Color.textSecondary : Color.textPrimary)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Zanim poprosisz").foregroundStyle(Color.textSecondary)
        } footer: {
            Text("Gdy wszystko będzie gotowe, pokaże się tu formularz.").foregroundStyle(Color.textSecondary)
        }
        .listRowBackground(Color.surface)
    }

    private static func need(_ id: String) -> LocalizedStringKey {
        switch id {
        case "age": "Konto ma co najmniej 30 dni"
        case "profile": "Zdjęcie profilowe i opis"
        case "posts": "Co najmniej 5 postów"
        case "clean": "Nic nie usunęliśmy od 90 dni"
        default: "Klucz dostępu w Bezpieczeństwie"
        }
    }

    private func load() async {
        #if DEBUG
        if let screen = ScreenTour.screen, screen.hasPrefix("verify") { state = .sample(ready: screen == "verify-form"); return }
        #endif
        do { state = try await AccountServer.verification() } catch { if state == nil { trouble = error.localizedDescription } }
    }

    private func send() {
        guard !sending, valid, let address, let other else { return }
        let photo = kind == "brand" ? nil : live.flatMap(Self.small)
        sending = true
        Task {
            defer { sending = false }
            do { state = try await AccountServer.askForBadge(kind: kind, link: address.absoluteString, second: other.absoluteString,
                                                               about: about, live: photo) }
            catch { trouble = error.localizedDescription }
        }
    }

    /// Large enough to read the code on it, and without the place it was taken at.
    private static func small(_ image: UIImage) -> Data? {
        let most = max(image.size.width, image.size.height), scale = min(1, 1600 / max(most, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.8)
    }
}

/// The camera of the system, the front one first. It takes a photo there and then; the gallery is not offered.
private struct LivePhotoCamera: UIViewControllerRepresentable {
    let done: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        if UIImagePickerController.isCameraDeviceAvailable(.front) { camera.cameraDevice = .front }
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(owner: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let owner: LivePhotoCamera
        init(owner: LivePhotoCamera) { self.owner = owner }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { owner.done(image) }
            owner.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { owner.dismiss() }
    }
}
