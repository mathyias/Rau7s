import Foundation

@main
struct AppLinkTests {
    static func read(_ text: String) -> AppLink? { URL(string: text).flatMap { AppLink($0) } }

    static func main() {
        for link in [AppLink.post("A1b2-C3"), .person("ann.lee_9")] { precondition(AppLink(link.url) == link) }
        precondition(AppLink.post("abc").url.absoluteString == "https://whostrendy.com/p/abc")
        precondition(read("trendy://p/abC") == .post("abC"))
        precondition(read("https://www.whostrendy.com/u/Ann") == .person("ann"))
        for text in ["https://whostrendy.com/", "https://whostrendy.com/privacy", "https://example.com/p/abc", "trendy://p",
                     "https://whostrendy.com/p/a%20b", "https://whostrendy.com/p/a/b", "http://whostrendy.com/p/abc"] {
            precondition(read(text) == nil, text)
        }
        print("App link tests passed")
    }
}
