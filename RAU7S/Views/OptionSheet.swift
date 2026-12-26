import SwiftUI

/// The window of the app for everything that is chosen or set over a page: the sheet of the system, as high as it needs.
enum OptionSheet {
    /// Lists that can be long end below the clock, which stands at the side of the folded Duo.
    static let tall = PresentationDetent.fraction(0.74)
}

/// The name of the window and the round way out of it.
struct SheetHead: View {
    let title: Text
    var symbol = "checkmark"
    var label: LocalizedStringKey = "Gotowe"
    let close: () -> Void

    var body: some View {
        HStack {
            title.font(.display(22)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            Button(action: close) {
                Image(systemName: symbol).font(.body.weight(.bold))
                    .foregroundStyle(symbol == "checkmark" ? Color.white : Color.textPrimary)
                    .frame(width: 52, height: 42)
                    .background(symbol == "checkmark" ? Color.brand : Color.ink.opacity(0.12), in: Tile())
                    .contentShape(Tile())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        }
        .padding(.horizontal, 16).padding(.top, 22)
    }
}

extension View {
    /// On the inside of a window: its colour, and the whole of its width.
    func optionSheet(_ scheme: ColorScheme) -> some View { modifier(SheetInside(scheme: scheme)) }
}

private struct SheetInside: ViewModifier {
    let scheme: ColorScheme
    /// With the keyboard the window rises to the clock, and then the column at the side has to stay free.
    @State private var typing = false

    func body(content: Content) -> some View {
        fitted(content
            // The column of the clock ends above the window, so nothing in it has to make room.
            .ignoresSafeArea(.container, edges: typing ? [] : .horizontal)
            .presentationDragIndicator(.visible)
            .presentationBackground { Color.surface.environment(\.colorScheme, scheme).ignoresSafeArea() }
            .environment(\.colorScheme, scheme)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false })
    }

    /// Unfolded the window may stand in the middle of the screen, and is then no higher than what is in it.
    @ViewBuilder private func fitted(_ content: some View) -> some View {
        if #available(iOS 18.0, *) {
            content.presentationSizing(.form.fitted(horizontal: false, vertical: true))
        } else {
            content
        }
    }
}
