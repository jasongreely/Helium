import Foundation

/// Shared parsing for the address field, home page, and helium: links.
enum BrowserURL {
    static func parse(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: { $0.isWhitespace }) else { return nil }
        let candidate = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "file"].contains(scheme) else { return nil }
        if url.isFileURL { return url }
        guard let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }

    static func sharedURL(_ input: String) -> URL? {
        guard input.lowercased().hasPrefix("helium://") else { return nil }
        let destination = String(input.dropFirst("helium://".count))
        guard let url = parse(destination), !url.isFileURL else { return nil }
        return url
    }
}
