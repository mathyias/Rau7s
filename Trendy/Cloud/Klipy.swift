import Foundation

/// The GIFs and stickers of KLIPY. The phone asks them directly and shows the files from where they lie; nothing of
/// theirs is kept by us (docs.klipy.com/integration-requirements). A message holds only the address of a GIF.
@MainActor
enum Klipy {
    enum Kind: String, CaseIterable, Identifiable { case gifs, stickers; var id: String { rawValue } }

    struct Page {
        var gifs: [Gif]
        var more: Bool
    }

    private static let key: String? = {
        let key = Bundle.main.object(forInfoDictionaryKey: "KlipyKey") as? String
        return key?.isEmpty == false ? key : nil
    }()
    static var available: Bool { key != nil }

    /// Files stay in memory only.
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = URLCache(memoryCapacity: 48 * 1024 * 1024, diskCapacity: 0)
        settings.timeoutIntervalForRequest = 15
        return URLSession(configuration: settings)
    }()

    /// Not the account: a number made up on this phone, so that KLIPY can tell people apart without knowing them.
    private static var customer: String {
        if let known = UserDefaults.standard.string(forKey: "klipy-customer") { return known }
        let new = UUID().uuidString
        UserDefaults.standard.set(new, forKey: "klipy-customer")
        return new
    }

    /// What is popular now is asked for once in ten minutes, however often the window opens.
    private static var popular: [Kind: (page: Page, at: Date)] = [:]

    static func find(_ kind: Kind, _ words: String, page: Int) async throws -> Page {
        guard let key else { throw URLError(.userAuthenticationRequired) }
        if words.isEmpty, page == 1, let known = popular[kind], Date().timeIntervalSince(known.at) < 600 { return known.page }
        var parts = URLComponents(string: "https://api.klipy.com/api/v1/\(key)/\(kind.rawValue)/\(words.isEmpty ? "trending" : "search")")!
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        parts.queryItems = [
            URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "per_page", value: "24"),
            URLQueryItem(name: "customer_id", value: customer), URLQueryItem(name: "content_filter", value: "high"),
            URLQueryItem(name: "format_filter", value: "gif"),
            URLQueryItem(name: "locale", value: "\(language)_\(Locale.current.region?.identifier ?? "US")"),
        ]
        if !words.isEmpty { parts.queryItems?.append(URLQueryItem(name: "q", value: words)) }
        guard let url = parts.url else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let answer = try JSONDecoder().decode(Answer.self, from: data).data
        let found = Page(gifs: (answer.data ?? []).compactMap(\.gif), more: answer.has_next ?? false)
        if words.isEmpty, page == 1 { popular[kind] = (found, Date()) }
        return found
    }

    /// They ask to be told which one was sent.
    static func sent(_ gif: Gif, words: String) {
        guard let key, let slug = gif.slug.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_"))),
              let url = URL(string: "https://api.klipy.com/api/v1/\(key)/\(gif.sticker ? "stickers" : "gifs")/share/\(slug)") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["customer_id": customer, "q": words])
        let ready = request
        Task { _ = try? await session.data(for: ready) }
    }

    static func file(_ gif: Gif) async throws -> Data {
        guard let url = gif.address else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 12_000_000 else { throw URLError(.badServerResponse) }
        return data
    }

    // MARK: What they answer

    private struct Answer: Decodable { let data: Rows }

    private struct Rows: Decodable {
        let data: [Row]?
        let has_next: Bool?
    }

    private struct Row: Decodable {
        let slug: String?
        let type: String?
        let file: [String: [String: File]]?

        /// The middle size, or the small one when that is heavy. Advertisements have no file of this shape and are left out.
        var gif: Gif? {
            guard let slug, type != "ad", let file else { return nil }
            let sizes = ["md", "sm", "hd", "xs"].compactMap { file[$0]?["gif"] }
            guard let one = sizes.first(where: { ($0.size ?? .max) < 1_500_000 }) ?? file["sm"]?["gif"] ?? sizes.last,
                  let width = one.width, let height = one.height, width > 0, height > 0 else { return nil }
            let gif = Gif(slug: slug, url: one.url, width: width, height: height, sticker: type == "sticker")
            return gif.address == nil ? nil : gif
        }
    }

    private struct File: Decodable {
        let url: String
        let width: Int?
        let height: Int?
        let size: Int?
    }
}
