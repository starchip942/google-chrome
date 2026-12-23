import Foundation

/// Today's trending searches from Google Trends' public feed. Kept in memory only.
actor Trends {
    static let shared = Trends()

    private var titles: [String] = []
    private var loadedAt = Date.distantPast
    private let session = URLSession(configuration: .ephemeral)

    func current() async -> [String] {
        if Date.now.timeIntervalSince(loadedAt) < 30 * 60 { return titles }
        // Google Trends doesn't cover every country, so fall back to the US.
        for country in [Locale.current.region?.identifier ?? "US", "US"] {
            guard let url = URL(string: "https://trends.google.com/trending/rss?geo=\(country)"),
                  let (data, _) = try? await session.data(from: url)
            else { continue }
            let found = TrendsFeed.titles(in: data)
            if !found.isEmpty {
                titles = found
                loadedAt = .now
                break
            }
        }
        return titles
    }
}

/// Reads the title of every item in the feed.
final class TrendsFeed: NSObject, XMLParserDelegate {
    private var titles: [String] = []
    private var path: [String] = []
    private var title = ""

    static func titles(in data: Data) -> [String] {
        let feed = TrendsFeed()
        let parser = XMLParser(data: data)
        parser.delegate = feed
        parser.parse()
        return feed.titles
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        path.append(name)
        if name == "item" { title = "" }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if path.suffix(2) == ["item", "title"] { title += string }
    }

    func parser(
        _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
    ) {
        path.removeLast()
        guard name == "item" else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, !titles.contains(trimmed) { titles.append(trimmed) }
    }
}
