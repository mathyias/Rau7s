import SwiftUI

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
    @State private var about = ""
    @State private var sending = false
    @State private var copied = false
    @State private var trouble: String?

    private var badge: String? { store.verified(store.viewer) }
    private var address: URL? {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace),
              let url = URL(string: text.contains("://") ? text : "https://" + text),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host()?.contains(".") == true else { return nil }
        return url
    }
    private var valid: Bool { address != nil && about.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 }
    /// The questions are there to be answered.
    private var asking: Bool {
        guard badge == nil, let state, state.open, ["new", "refused"].contains(state.status) else { return false }
        return state.plus || !state.paid
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Avatar(person: store.viewer, size: 76)
                    HStack(spacing: 6) {
                        Text(store.name(store.viewer))
                        // As it will look; it stands for real beside the name only once it has been given.
                        Image(systemName: "checkmark.square.fill").symbolRenderingMode(.palette)
                            .foregroundStyle(.white, badge == nil ? Color.textSecondary.opacity(0.45) : Color.brand)
                            .imageScale(.small).accessibilityHidden(true)
                    }
                    .font(.display(22)).lineLimit(1).minimumScaleFactor(0.7)
                    if let words { Text(words).font(.subheadline).foregroundStyle(Color.textSecondary).multilineTextAlignment(.center) }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if state == nil, trouble == nil {
                HStack { Spacer(); RaulsLoader(); Spacer() }.listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            if badge == nil, let state, state.paid, !state.plus, state.status != "open" {
                Section {
                    if plus.offered || plus.active {
                        NavigationLink { PlusPage().backTile() } label: { Label("Zobacz Trendy+", systemImage: "plus").font(.body.weight(.semibold)) }
                    }
                } footer: {
                    Text("Znaczek jest częścią Trendy+. Po zakupie wrócisz tutaj i poprosisz o sprawdzenie konta.")
                }
                .listRowBackground(Color.surface)
            }
            if badge == nil, let state, state.status == "refused", let note = state.note {
                Section("Dlaczego nie tym razem") { Text(verbatim: note) }.listRowBackground(Color.surface)
            }
            if asking, let state { questions(state) }
        }
        .settingsPage("Weryfikacja")
        .rail {
            if sending { RailBusy() } else if asking {
                Button(action: send) { RailLabel("Wyślij", "paperplane.fill") }.disabled(!valid)
            }
        }
        .notice("Weryfikacja", $trouble)
        .task { await load() }
        .onChange(of: plus.active) { Task { await load() } }
    }

    private var words: LocalizedStringKey? {
        switch badge {
        case "official": return "To oficjalne konto Trendy."
        case .some: return "Twoje konto jest zweryfikowane. Żeby zmienić nazwę lub nick, napisz do wsparcia."
        case nil: break
        }
        guard let state else { return nil }
        switch state.status {
        case "open": return "Sprawdzamy Twoje konto. Damy znać powiadomieniem."
        case "approved": return "Konto jest sprawdzone. Znaczek wróci razem z Trendy+."
        default: return state.open ? "Znaczek mówi innym, że to naprawdę Ty. Najpierw sprawdzamy konto, więc nie dostaje go każdy." : "Teraz nie przyjmujemy próśb o znaczek."
        }
    }

    @ViewBuilder private func questions(_ state: AccountServer.Verification) -> some View {
        Section("Kim jesteś") {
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
            TextField("Link", text: $link, prompt: Text("Twoja strona lub profil w innej apce"))
                .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("O Tobie", text: $about, prompt: Text("Kim jesteś i skąd ludzie Cię znają"), axis: .vertical).lineLimit(2...6)
                .onChange(of: about) { _, value in if value.count > 500 { about = String(value.prefix(500)) } }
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
            Text("Wstaw ten kod na stronie z linku, np. w opisie profilu. Tak sprawdzimy, że należy do Ciebie. Po naszej odpowiedzi możesz go usunąć. O dokument tożsamości nigdy nie prosimy.")
        }
        .listRowBackground(Color.surface)
    }

    private func load() async {
        #if DEBUG
        if ScreenTour.screen == "verify" { state = .sample; return }
        #endif
        do { state = try await AccountServer.verification() } catch { if state == nil { trouble = error.localizedDescription } }
    }

    private func send() {
        guard !sending, let address else { return }
        sending = true
        Task {
            defer { sending = false }
            do { state = try await AccountServer.askForBadge(kind: kind, link: address.absoluteString, about: about) }
            catch { trouble = error.localizedDescription }
        }
    }
}
