import SwiftUI

/// Editing a post changes the caption only: the picture and the frames stay as they were taken.
@MainActor
struct EditCaptionView: View {
    let caption: String
    let save: @MainActor (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var writing = true
    @State private var saving = false
    @State private var failure: String?

    private var changed: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines) != caption.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                HStack(alignment: .bottom, spacing: 8) {
                    MentionButton(text: $text).padding(.bottom, 4)
                    TagButton(text: $text).padding(.bottom, 4)
                    TagField(placeholder: "Dodaj opis…", text: $text, focused: $writing, maxLines: 8)
                        .padding(.horizontal, 14).padding(.vertical, 2)
                        .liquidGlass(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                MentionSuggestions(text: $text)
                TagSuggestions(text: $text)
                Label("Zmieniasz tylko opis. Zdjęcie i nagranie RAULS zostają bez zmian.", systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let failure {
                    Text(failure).font(.footnote).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Color.canvas.ignoresSafeArea())
            .navigationTitle("Edytuj post")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Anuluj") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if saving {
                        RaulsLoader()
                    } else {
                        Button("Zapisz") { commit() }.disabled(!changed)
                    }
                }
            }
        }
        .onAppear { text = caption }
        .interactiveDismissDisabled(saving)
    }

    private func commit() {
        saving = true
        failure = nil
        Task {
            do {
                try await save(text.trimmingCharacters(in: .whitespacesAndNewlines))
                dismiss()
            } catch {
                failure = error.localizedDescription
                saving = false
            }
        }
    }
}
