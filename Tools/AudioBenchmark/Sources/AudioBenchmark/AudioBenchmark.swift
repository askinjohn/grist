import Foundation
import FluidAudio

/// Isolated local evaluation. Never opens Quern's database or edits a saved meeting.
@main
struct AudioBenchmark {
    struct Segment: Codable {
        let start: Double
        let end: Double
        let speaker: String
    }

    struct Report: Codable {
        let engine: String
        let mode: String
        let audioSeconds: Double
        let preparationSeconds: Double
        let processingSeconds: Double
        let text: String?
        let tokens: [TokenTiming]?
        let speakers: [Segment]?
        var chunks: [Chunk]? = nil
    }

    struct Chunk: Codable {
        let start: Double
        let duration: Double
        let processingSeconds: Double
        let text: String
    }

    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 4, ["transcribe", "diarize", "chunks"].contains(args[1]) else {
            throw NSError(domain: "AudioBenchmark", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Usage: AudioBenchmark transcribe|diarize|chunks INPUT.wav OUTPUT.json. First use downloads model files; audio stays local."
            ])
        }
        let input = URL(fileURLWithPath: args[2])
        let output = URL(fileURLWithPath: args[3])
        guard !FileManager.default.fileExists(atPath: output.path) else {
            throw NSError(domain: "AudioBenchmark", code: 2, userInfo: [NSLocalizedDescriptionKey: "Output exists; choose a new filename."])
        }
        let samples = try AudioConverter().resampleAudioFile(input)
        guard !samples.isEmpty else {
            throw NSError(domain: "AudioBenchmark", code: 3, userInfo: [NSLocalizedDescriptionKey: "Input has no audio samples."])
        }
        let started = Date()
        var report: Report
        if args[1] == "transcribe" || args[1] == "chunks" {
            let models = try await AsrModels.downloadAndLoad(version: .v3)
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)
            let ready = Date()
            if args[1] == "chunks" {
                var chunks: [Chunk] = []
                // Independent five-second windows, as used by Quern's live Whisper path.
                // Models stay loaded; decoder state is reset so unrelated clips do not share context.
                for start in [30.0, 60, 90, 120, 150, 180, 210, 235] {
                    let lower = Int(start * 16_000)
                    let upper = min(samples.count, lower + 80_000)
                    guard lower < upper else { continue }
                    var state = TdtDecoderState.make()
                    let began = Date()
                    let result = try await manager.transcribe(Array(samples[lower..<upper]), decoderState: &state)
                    chunks.append(Chunk(start: start, duration: Double(upper - lower) / 16_000,
                                        processingSeconds: Date().timeIntervalSince(began), text: result.text))
                }
                report = Report(engine: "FluidAudio 0.18.4 / Parakeet v3", mode: args[1],
                                audioSeconds: chunks.reduce(0) { $0 + $1.duration },
                                preparationSeconds: ready.timeIntervalSince(started), processingSeconds: Date().timeIntervalSince(ready),
                                text: nil, tokens: nil, speakers: nil)
                report.chunks = chunks
            } else {
                var state = TdtDecoderState.make()
                let result = try await manager.transcribe(samples, decoderState: &state)
                report = Report(engine: "FluidAudio 0.18.4 / Parakeet v3", mode: args[1],
                                audioSeconds: Double(samples.count) / 16_000,
                                preparationSeconds: ready.timeIntervalSince(started), processingSeconds: Date().timeIntervalSince(ready),
                                text: result.text, tokens: result.tokenTimings, speakers: nil)
            }
        } else {
            let manager = OfflineDiarizerManager()
            try await manager.prepareModels()
            let ready = Date()
            let result = try await manager.process(audio: samples)
            report = Report(engine: "FluidAudio 0.18.4 / offline diarizer", mode: args[1],
                            audioSeconds: Double(samples.count) / 16_000,
                            preparationSeconds: ready.timeIntervalSince(started), processingSeconds: Date().timeIntervalSince(ready),
                            text: nil, tokens: nil,
                            speakers: result.segments.map { Segment(start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds), speaker: $0.speakerId) })
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(report).write(to: output, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: output.path)
        print("Completed \(report.mode): \(Int(report.audioSeconds))s audio in \(String(format: "%.2f", report.processingSeconds))s (model preparation excluded).")
    }
}
