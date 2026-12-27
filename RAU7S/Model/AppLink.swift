import Foundation

/// The addresses that lead into the app: whostrendy.com/p/POST and whostrendy.com/u/NICK. The page on the web that stands
/// behind them hands over with the same path under trendy://.
enum AppLink: Equatable, Sendable {
    case post(String)
    case person(String)

    static let host = "whostrendy.com"

    init?(_ url: URL) {
        let parts: [String]
        switch url.scheme?.lowercased() {
        case "https":
            guard let host = url.host()?.lowercased(), host == Self.host || host == "www." + Self.host else { return nil }
            parts = url.pathComponents.filter { $0 != "/" }
        case "trendy": parts = [url.host() ?? ""] + url.pathComponents.filter { $0 != "/" }
        default: return nil
        }
        guard parts.count == 2, (1...128).contains(parts[1].count),
              parts[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }) else { return nil }
        switch parts[0] {
        case "p": self = .post(parts[1])
        case "u": self = .person(parts[1].lowercased())
        default: return nil
        }
    }

    var url: URL {
        let path = switch self {
        case .post(let id): "p/" + id
        case .person(let nick): "u/" + nick
        }
        return URL(string: "https://\(Self.host)/")!.appending(path: path)
    }
}
