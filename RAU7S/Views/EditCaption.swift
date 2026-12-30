import SwiftUI

/// Editing a post changes the caption only: the picture and the frames stay as they were taken.
@MainActor
struct EditCaptionView: View {
    let caption: String
    let place: String?
    /// The words, and whether the place is to be taken off.
    let save: @MainActor (String, Bool) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var writing = true
    @State private var unplaced = false
    @State private var saving = false
    @State private var failure: String?

    private var changed: Bool { unplaced || text.trimmingCharacters(in: .whitespacesAndNewlines) != caption.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                HStack(alignment: .bottom, spacing: 8) {
                    MentionButton(text: $text).padding(.bottom, 4)
                    TagButton(text: $text).padding(.bottom, 4)
                    TagField(placeholder: "Dodaj opis…", text: $text, focused: $writing, maxLines: 8).modifier(CaptionLimit(text: $text))
                        .padding(.horizontal, 14).padding(.vertical, 2)
                        .liquidGlass(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                MentionSuggestions(text: $text)
                TagSuggestions(text: $text)
                if let place, !unplaced {
                    HStack(spacing: 8) {
                        PlaceText(place).font(.subheadline.weight(.semibold))
                        Button { withAnimation { unplaced = true } } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color.textSecondary)
                                .frame(width: 40, height: 40).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Usuń miejsce")
                        Spacer(minLength: 0)
                    }
                }
                Label("Zmieniasz tylko opis. Zdjęcie albo film zostaje bez zmian.", systemImage: "lock")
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
            .centeredTitle("Edytuj post")
            .rail {
                if saving {
                    RailBusy()
                } else {
                    Button(action: commit) { RailLabel("Zapisz", "checkmark") }.disabled(!changed)
                }
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("Anuluj").disabled(saving)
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
                try await save(text.trimmingCharacters(in: .whitespacesAndNewlines), unplaced)
                dismiss()
            } catch {
                failure = error.localizedDescription
                saving = false
            }
        }
    }
}
