import Foundation
import Testing
@testable import quern

struct WhisperLanguageTests {
    @Test func whisperUsesAutomaticLanguageDetection() {
        let arguments = WhisperTranscriber.transcriptionArguments(model: "model.bin", audio: "meeting.wav")

        #expect(arguments == ["-m", "model.bin", "-f", "meeting.wav", "-l", "auto", "-nt", "-otxt"])
    }

    @Test func translationPassUsesWhisperEnglishTranslationTask() {
        let arguments = WhisperTranscriber.transcriptionArguments(
            model: "model.bin",
            audio: "meeting.wav",
            translateToEnglish: true
        )

        #expect(arguments == ["-m", "model.bin", "-f", "meeting.wav", "-l", "auto", "-tr", "-nt", "-otxt"])
    }

    @Test func bundledModelSelectionPrefersMultilingualModels() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let english = directory.appendingPathComponent("ggml-base.en.bin")
        let multilingual = directory.appendingPathComponent("ggml-base.bin")
        try Data().write(to: english)
        try Data().write(to: multilingual)

        #expect(WhisperTranscriber.resolveBundledModel(in: directory.path, preferFast: false) == multilingual.path)
    }
}
