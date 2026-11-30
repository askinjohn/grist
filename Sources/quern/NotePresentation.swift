import Foundation

enum NotePresentation {
    /// The reader already has a title. Keep the saved Markdown intact and omit only an identical leading H1.
    static func readingBody(_ markdown: String, title: String) -> String {
        var lines = markdown.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return markdown }
        let first = lines[index].trimmingCharacters(in: .whitespaces)
        guard first.hasPrefix("# "),
              first.dropFirst(2).trimmingCharacters(in: .whitespaces)
                .caseInsensitiveCompare(title.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame else { return markdown }
        lines.removeSubrange(0...index)
        while lines.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeFirst() }
        return lines.joined(separator: "\n")
    }
}
