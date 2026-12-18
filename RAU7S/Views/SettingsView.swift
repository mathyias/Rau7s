import FirebaseAuth
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var store: SocialStore
    @State private var signingOut = false
    @State private var message: String?
    @State private var sendingReset = false

    private var email: String { Auth.auth().currentUser?.email ?? "" }
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            Section("Konto") {
                LabeledContent("Nazwa", value: store.name(store.viewer))
                LabeledContent("Uchwyt", value: store.handle(store.viewer))
                if !email.isEmpty { LabeledContent("E-mail", value: email) }
                Button {
                    Task { await resetPassword() }
                } label: {
                    HStack {
                        Text("Zmień hasło (wyślij link na e-mail)")
                        if sendingReset { Spacer(); ProgressView() }
                    }
                }
                .disabled(email.isEmpty || sendingReset)
            }
            Section {
                Label("Zdjęcie główne widzą wszyscy.", systemImage: "photo")
                Label("Klatki RAULS widzą tylko znajomi, po obustronnej akceptacji zaproszenia.",
                      systemImage: "person.2")
                Label("Usunięcie znajomego od razu odbiera mu dostęp do klatek.",
                      systemImage: "person.fill.xmark")
            } header: {
                Text("Prywatność")
            } footer: {
                Text("Zestawu klatek RAULS nie można wyłączyć ani usunąć po zrobieniu zdjęcia.")
            }
            Section("O aplikacji") {
                LabeledContent("Wersja", value: version)
            }
            Section {
                Button("Wyloguj się", role: .destructive) { signingOut = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(NightBackdrop())
        .navigationTitle("Ustawienia")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Color.brand)
        .confirmationDialog("Wylogować się z konta?", isPresented: $signingOut, titleVisibility: .visible) {
            Button("Wyloguj się", role: .destructive) {
                do { try session.signOut() } catch { message = error.localizedDescription }
            }
            Button("Anuluj", role: .cancel) {}
        }
        .alert("Ustawienia", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func resetPassword() async {
        sendingReset = true
        defer { sendingReset = false }
        do {
            try await session.reset(email: email)
            message = "Wysłaliśmy link do zmiany hasła na \(email)."
        } catch {
            message = error.localizedDescription
        }
    }
}
