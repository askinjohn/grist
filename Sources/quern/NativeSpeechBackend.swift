import Foundation
import FluidAudio

/// Serializes native model work independently of SwiftUI and preserves the existing audio archive.
actor NativeSpeechBackend {
    static let shared = NativeSpeechBackend()
    private var busy = false

    /// Presence check only: never loads models or starts a network request from Settings.
    func modelsDownloaded() -> Bool {
        guard AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: .v3), version: .v3) else { return false }
        let directory = OfflineDiarizerModels.defaultModelsDirectory().appendingPathComponent(Repo.diarizer.folderName)
        return ModelNames.OfflineDiarizer.requiredModels.allSatisfy {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path)
        }
    }

    func prepare() async throws {
        guard !busy else { throw failure("Speech processing is already in progress.") }
        busy = true
        defer { busy = false }
        _ = try await AsrModels.downloadAndLoad(version: .v3)
        let diarizer = OfflineDiarizerManager()
        try await diarizer.prepareModels()
    }

    func transcribe(_ audio: URL) async throws -> String {
        guard !busy else { throw failure("Speech processing is already in progress.") }
        busy = true
        defer { busy = false }
        let models = try await AsrModels.downloadAndLoad(version: .v3)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        try Task.checkCancellation()
        var state = TdtDecoderState.make()
        let result = try await manager.transcribe(audio, decoderState: &state)
        guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw failure("No speech was recognized.")
        }
        var speakerTurns: [SpeakerTranscript.Turn] = []
        do {
            let diarizer = OfflineDiarizerManager()
            try await diarizer.prepareModels()
            try Task.checkCancellation()
            let speakers = try await diarizer.process(audio)
            var labels: [String: String] = [:]
            for segment in speakers.segments.sorted(by: { $0.startTimeSeconds < $1.startTimeSeconds }) {
                if labels[segment.speakerId] == nil { labels[segment.speakerId] = "Speaker \(labels.count + 1)" }
                speakerTurns.append(.init(start: Double(segment.startTimeSeconds), end: Double(segment.endTimeSeconds),
                                          speaker: labels[segment.speakerId]!, text: ""))
            }
        } catch is CancellationError { throw CancellationError() }
        catch {
            // Keep recognized text when only diarization fails; never manufacture speaker names.
            QuernLog.log("[NativeSpeech] speaker assignment unavailable; keeping plain transcript")
        }

        var turns: [SpeakerTranscript.Turn] = []
        if !speakerTurns.isEmpty {
            for word in buildWordTimings(from: result.tokenTimings ?? []) {
                let label = SpeakerTranscript.speaker(for: word.startTime, end: word.endTime, in: speakerTurns)
                if let last = turns.last, last.speaker == label, word.startTime - last.end < 2, last.text.count < 600 {
                    turns[turns.count - 1].text += " " + word.word
                    turns[turns.count - 1].end = word.endTime
                } else {
                    turns.append(.init(start: word.startTime, end: word.endTime, speaker: label, text: word.word))
                }
            }
        }
        try Task.checkCancellation()
        let transcript = SpeakerTranscript(version: 1, engine: "FluidAudio 0.18.4 / Parakeet v3", originalText: result.text, turns: turns)
        // Sidecar retains the structured result; the existing text field remains compatible with search and exports.
        let sidecar = audio.deletingLastPathComponent().appendingPathComponent("speaker-transcript.json")
        let data = try JSONEncoder().encode(transcript)
        try data.write(to: sidecar, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sidecar.path)
        QuernLog.log("[NativeSpeech] final transcript complete; speakerTurns=\(turns.count)")
        return transcript.markdown
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "NativeSpeech", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
