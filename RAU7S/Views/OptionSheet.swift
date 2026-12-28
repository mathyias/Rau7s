import SwiftUI

/// The window of the app for everything that is chosen or set over a page: the sheet of the system, as high as it needs.
enum OptionSheet {
    /// Lists that can be long end below the clock, which stands at the side of the folded Duo. Music or a call puts the
    /// Dynamic Island above the clock and moves it further down; nobody tells an app about that, so there is always room.
    static let tall = PresentationDetent.fraction(0.58)
}

/// The name of the window and the round way out of it.
struct SheetHead<Middle: View>: View {
    let title: Text
    var symbol = "checkmark"
    var label: LocalizedStringKey = "Gotowe"
    let close: () -> Void
    /// What stands between the two.
    @ViewBuilder let middle: () -> Middle

    var body: some View {
        HStack {
            title.font(.display(17)).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            middle().padding(.trailing, 6)
            Button(action: close) {
                Image(systemName: symbol).font(.subheadline.weight(.bold))
                    .foregroundStyle(symbol == "checkmark" ? Color.white : Color.textPrimary)
                    .frame(width: 46, height: 36)
                    .background(symbol == "checkmark" ? Color.brand : Color.ink.opacity(0.12), in: Tile())
                    // Smaller to the eye than to the finger.
                    .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        }
        .padding(.horizontal, 16).padding(.top, 16)
    }
}

extension SheetHead where Middle == EmptyView {
    init(title: Text, symbol: String = "checkmark", label: LocalizedStringKey = "Gotowe", close: @escaping () -> Void) {
        self.init(title: title, symbol: symbol, label: label, close: close) { EmptyView() }
    }
}

extension View {
    /// On the inside of a window: its glass, and the whole of its width.
    func optionSheet(_ scheme: ColorScheme) -> some View { modifier(SheetInside(scheme: scheme)) }
}

private struct SheetInside: ViewModifier {
    let scheme: ColorScheme
    /// With the keyboard the window rises to the clock, and then the column at the side has to stay free.
    @State private var typing = false

    func body(content: Content) -> some View {
        content
            // The column of the clock ends above the window, so nothing in it has to make room.
            .ignoresSafeArea(.container, edges: typing ? [] : .horizontal)
            .presentationDragIndicator(.visible)
            .modifier(SheetGlass())
            // The glass is the system's, so the system has to know whether it lies on a dark page, as in the camera.
            .preferredColorScheme(scheme)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
    }
}

/// From iOS 26 a window that does not fill the screen is of Liquid Glass by itself, as long as nothing is laid under it.
private struct SheetGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content.presentationBackground(.regularMaterial)
        }
    }
}
