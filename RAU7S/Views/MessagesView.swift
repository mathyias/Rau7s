import SwiftUI

/// Placeholder for the private conversations that arrive in a later stage.
struct MessagesView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Wiadomości", systemImage: "bubble.left")
        } description: {
            Text("Prywatne rozmowy ze znajomymi pojawią się tutaj.")
        }
        .background(NightBackdrop())
        .navigationTitle("Wiadomości")
        .navigationBarTitleDisplayMode(.inline)
    }
}
