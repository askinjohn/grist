import Foundation

/// Text-only reconciliation for overlapping local ASR windows. Final ASR remains authoritative.
enum LiveTranscriptText {
    static func speechOnly(_ text: String) -> String? {
        let cleaned = text.replacingOccurrences(
            of: #"(?i)\[(?:blank_audio|silence|music|applause|laughter|inaudible)\]"#,
            with: "", options: .regularExpression
        ).split(separator: "\n").filter { line in
            line.range(of: #"(?i)^\s*\((?:music|silence|applause|laughter|crickets chirping|background noise)\)\s*$"#,
                       options: .regularExpression) == nil
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    static func merging(_ existing: String, with incoming: String) -> String {
        guard let incoming = speechOnly(incoming) else { return existing }
        guard !existing.isEmpty else { return incoming }
        let old = existing.split(whereSeparator: \.isWhitespace).map(String.init)
        let new = incoming.split(whereSeparator: \.isWhitespace).map(String.init)
        let limit = min(old.count, new.count, 40)
        guard limit > 0 else { return existing }
        func normalized(_ word: String) -> String {
            word.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        for count in stride(from: limit, through: 1, by: -1) {
            let tail = old.suffix(count).map(normalized)
            let head = new.prefix(count).map(normalized)
            guard tail == head, tail.allSatisfy({ !$0.isEmpty }) else { continue }
            // One ordinary word is not enough evidence to remove a repeated phrase.
            guard count > 1 || count == new.count else { continue }
            let prefix = old.dropLast(count).joined(separator: " ")
            return prefix.isEmpty ? incoming : prefix + " " + incoming
        }
        return existing + "\n" + incoming
    }
}

/// Poll frequently, consume complete windows, and let audio timestamps determine progress.
struct LiveTranscriptCadence {
    let windowSeconds: Double
    let overlapSeconds: Double
    private(set) var nextStart = 0.0

    init(windowSeconds: Double = 5, overlapSeconds: Double = 1.2) {
        precondition(windowSeconds > 0 && overlapSeconds >= 0 && overlapSeconds < windowSeconds)
        self.windowSeconds = windowSeconds
        self.overlapSeconds = overlapSeconds
    }

    mutating func reset() { nextStart = 0 }
    mutating func consumed(start: Double, end: Double) {
        nextStart = max(start + 0.1, end - overlapSeconds)
    }
}
