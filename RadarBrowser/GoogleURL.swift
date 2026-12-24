import Foundation

/// Turns what was typed into a page to open: a web address, or a Google search.
enum GoogleURL {
    static func destination(for input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return address(from: text) ?? search(text)
    }

    static func search(_ query: String, feelingLucky: Bool = false) -> URL? {
        var components = URLComponents(string: "https://www.google.com/search")
        var items = [URLQueryItem(name: "q", value: query)]
        if feelingLucky { items.append(URLQueryItem(name: "btnI", value: "1")) }
        components?.queryItems = items
        // URLComponents leaves "+" alone, but Google reads it as a space ("c++").
        let encoded = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = encoded
        return components?.url
    }

    private static func address(from text: String) -> URL? {
        guard !text.contains(where: \.isWhitespace) else { return nil }

        let lowercased = text.lowercased()
        if lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://") {
            guard let url = URL(string: text), url.host()?.isEmpty == false else { return nil }
            return url
        }

        guard let components = URLComponents(string: "https://" + text),
              let host = components.host, !host.isEmpty
        else { return nil }

        // "name@site.com" is an email address to look up. With a password it's an address to open,
        // and must not end up in a search.
        if components.user != nil, components.password == nil { return nil }

        let isIPv6 = text.hasPrefix("[")
        let isLocalName = !host.contains(".") && (components.port != nil || components.password != nil)
        if host == "localhost" || isIPv4(host) || isIPv6 || isLocalName {
            return URL(string: "http://" + text)
        }

        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1,
              labels.allSatisfy({ !$0.isEmpty }),
              let ending = labels.last, ending.count > 1,
              ending.hasPrefix("xn--") || ending.allSatisfy(\.isLetter)
        else { return nil }
        return components.url
    }

    private static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
    }
}
