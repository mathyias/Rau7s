import SwiftUI

/// The sign that stands in our mail to one person and in their settings: a rhythm of strokes and dots, one of them in our
/// orange. The server keeps it as "LDMWSLDMS4" (functions/mail.js): nine shapes and the place of the orange one.
struct MailSign: View {
    private let shapes: [Character]
    private let place: Int

    init?(_ code: String) {
        let all = Array(code)
        guard all.count == 10, let place = all[9].wholeNumberValue, (1...9).contains(place),
              all.prefix(9).allSatisfy({ Self.stroke($0) != nil }) else { return nil }
        shapes = Array(all.prefix(9))
        self.place = place
    }

    var body: some View {
        HStack(spacing: 11) {
            ForEach(shapes.indices, id: \.self) { index in
                VStack(spacing: 12) {
                    let parts = Self.stroke(shapes[index])?.parts ?? []
                    ForEach(parts.indices, id: \.self) { part in
                        Capsule().fill(index + 1 == place ? Color(red: 0.949, green: 0.275, blue: 0.075) : Color.textPrimary)
                            .frame(width: 12, height: parts[part])
                    }
                }
            }
        }
        .frame(height: 56)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: words))
    }

    private var words: String {
        shapes.enumerated().map { index, shape in
            (Self.stroke(shape)?.name ?? "") + (index + 1 == place ? " (" + String(localized: "pomarańczowa") + ")" : "")
        }.joined(separator: ", ")
    }

    private static func stroke(_ shape: Character) -> (parts: [CGFloat], name: String)? {
        switch shape {
        case "D": ([12], String(localized: "kropka"))
        case "S": ([24], String(localized: "krótka"))
        case "M": ([38], String(localized: "średnia"))
        case "L": ([56], String(localized: "długa"))
        case "W": ([22, 22], String(localized: "przerwana"))
        default: nil
        }
    }
}
