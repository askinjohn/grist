import Foundation
import Testing
@testable import quern

struct SpeakerTranscriptTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["QUERN_NATIVE_AUDIO_FIXTURE"] != nil))
    func cachedModelsAreDetectedWithoutDownloading() async {
        #expect(await NativeSpeechBackend.shared.modelsDownloaded())
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["QUERN_NATIVE_AUDIO_FIXTURE"] != nil))
    func nativeBackendProducesPersistedSpeakerTranscript() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["QUERN_NATIVE_AUDIO_FIXTURE"])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let audio = directory.appendingPathComponent("mono.wav")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: audio)
        let text = try await NativeSpeechBackend.shared.transcribe(audio)
        let saved = try JSONDecoder().decode(SpeakerTranscript.self, from: Data(contentsOf: directory.appendingPathComponent("speaker-transcript.json")))
        #expect(!saved.originalText.isEmpty)
        #expect(!saved.turns.isEmpty)
        #expect(text == saved.markdown)
        #expect(saved.turns.allSatisfy { $0.start >= 0 && $0.end >= $0.start && !$0.text.isEmpty })
    }

    @Test func attributesWordsByOverlapAndLeavesGapsUnknown() {
        let turns: [SpeakerTranscript.Turn] = [
            .init(start: 1, end: 3, speaker: "Speaker 1", text: ""),
            .init(start: 3, end: 5, speaker: "Speaker 2", text: "")
        ]
        #expect(SpeakerTranscript.speaker(for: 2.8, end: 3.6, in: turns) == "Speaker 2")
        #expect(SpeakerTranscript.speaker(for: 6, end: 7, in: turns) == "Unknown speaker")
        #expect(SpeakerTranscript.speaker(for: 0, end: 1, in: turns) == "Unknown speaker")
    }

    @Test func structuredResultRoundTripsAndPlainTextSurvivesMissingTurns() throws {
        let plain = SpeakerTranscript(version: 1, engine: "test", originalText: "Original text", turns: [])
        #expect(plain.markdown == "Original text")
        let transcript = SpeakerTranscript(version: 1, engine: "test", originalText: "Hello", turns: [
            .init(start: 65, end: 67, speaker: "Speaker 1", text: "Hello")
        ])
        let decoded = try JSONDecoder().decode(SpeakerTranscript.self, from: JSONEncoder().encode(transcript))
        #expect(decoded.turns == transcript.turns)
        #expect(decoded.markdown == "**01:05 · Speaker 1**\n\nHello")
    }
}
