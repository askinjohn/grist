import Foundation

/// Stable app representation independent of a speech SDK. Speaker IDs are anonymous, not identities.
struct SpeakerTranscript: Codable, Sendable {
    struct Turn: Codable, Sendable, Equatable {
        var start: Double
        var end: Double
        var speaker: String
        var text: String
    }

    let version: Int
    let engine: String
    let originalText: String
    let turns: [Turn]

    var markdown: String {
        guard !turns.isEmpty else { return originalText }
        return turns.map { turn in
            let seconds = max(0, Int(turn.start))
            let time = String(format: "%02d:%02d", seconds / 60, seconds % 60)
            return "**\(time) · \(turn.speaker)**\n\n\(turn.text)"
        }.joined(separator: "\n\n")
    }

    static func speaker(for start: Double, end: Double, in turns: [Turn]) -> String {
        let overlaps = turns.map { ($0.speaker, max(0, min(end, $0.end) - max(start, $0.start))) }
        guard let best = overlaps.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return "Unknown speaker" }
        return best.0
    }
}
