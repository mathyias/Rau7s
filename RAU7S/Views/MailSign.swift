import SwiftUI

/// The sign that stands in our mail to one person and in their settings: five tiles in colours, the T on one of them, like
/// places in a trend. The server keeps it as "BGYPO3" (functions/mail.js), five colours and the place of the T.
struct MailSign: View {
    private let letters: [Character]
    private let place: Int

    init?(_ code: String) {
        let all = Array(code)
        guard all.count == 6, let place = all[5].wholeNumberValue, (1...5).contains(place),
              all.prefix(5).allSatisfy({ Self.colour($0) != nil }) else { return nil }
        letters = Array(all.prefix(5))
        self.place = place
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                ForEach(letters.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Self.colour(letters[index])?.fill ?? .clear)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 46)
                        .overlay {
                            if index + 1 == place {
                                Image("TrendMark").renderingMode(.template).resizable().scaledToFit()
                                    .foregroundStyle(.white).padding(13)
                            }
                        }
                }
            }
            // In words as well, for whoever does not tell the colours apart.
            Text(verbatim: words).font(.footnote.weight(.semibold)).foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: words))
    }

    private var words: String {
        letters.enumerated().map { index, letter in
            (Self.colour(letter)?.name ?? "") + (index + 1 == place ? " T" : "")
        }.joined(separator: ", ")
    }

    private static func colour(_ letter: Character) -> (fill: Color, name: String)? {
        switch letter {
        case "O": (Color(red: 0.949, green: 0.275, blue: 0.075), String(localized: "pomarańczowy"))
        case "Y": (Color(red: 0.941, green: 0.706, blue: 0), String(localized: "żółty"))
        case "G": (Color(red: 0.122, green: 0.647, blue: 0.357), String(localized: "zielony"))
        case "B": (Color(red: 0.114, green: 0.435, blue: 0.910), String(localized: "niebieski"))
        case "V": (Color(red: 0.541, green: 0.247, blue: 0.820), String(localized: "fioletowy"))
        case "P": (Color(red: 0.949, green: 0.361, blue: 0.635), String(localized: "różowy"))
        default: nil
        }
    }
}
