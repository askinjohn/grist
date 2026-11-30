import Foundation

/// Shared input validation for creation and import. No view owns URL parsing.
enum ImportURLParser {
    private static let links = try! NSRegularExpression(pattern: #"https?://[^\s<>\"'`\[\]{}|\\^]+"#, options: .caseInsensitive)

    static func parse(_ raw: String) -> [String] {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return [] }
        let ns = input as NSString
        let explicit = links.matches(in: input, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }
        let candidates = explicit.isEmpty ? input.split(whereSeparator: \.isWhitespace).map(String.init) : explicit
        var seen = Set<String>()
        return candidates.compactMap { candidate in
            var text = candidate.replacingOccurrences(of: "&amp;", with: "&")
            while let last = text.last, ".,;:!?>\"'".contains(last) { text.removeLast() }
            while text.last == ")", text.filter({ $0 == ")" }).count > text.filter({ $0 == "(" }).count { text.removeLast() }
            let isBare = !text.contains("://")
            if isBare { text = "https://" + text }
            guard let url = URL(string: text), let host = url.host, !host.isEmpty,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  !isBare || host.contains(".") || host == "localhost",
                  seen.insert(text).inserted else { return nil }
            return text
        }
    }
}
