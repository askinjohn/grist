import AVFoundation
import Foundation
import Testing
@testable import quern

struct LiveAudioBufferTests {
    @Test func microphoneArchiveStillEncodesAACFromDevicePCM() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mic-test-\(UUID()).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000)!
        input.frameLength = input.frameCapacity
        for frame in 0..<48_000 {
            input.floatChannelData![0][frame] = 0.25 * sin(Float(frame) * 2 * .pi * 440 / 48_000)
        }
        do {
            let file = try MicrophoneCapture.makeRecordingFile(at: url, format: format)
            try file.write(from: input)
        }
        let saved = try AVAudioFile(forReading: url)
        #expect(saved.length >= 48_000)
        let decoded = AVAudioPCMBuffer(pcmFormat: saved.processingFormat, frameCapacity: 48_000)!
        try saved.read(into: decoded)
        let samples = UnsafeBufferPointer(start: decoded.floatChannelData![0], count: Int(decoded.frameLength))
        #expect(samples.contains { abs($0) > 0.1 })
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["QUERN_LIVE_AUDIO_FIXTURE"] != nil))
    func completedLiveSnapshotReachesWhisper() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["QUERN_LIVE_AUDIO_FIXTURE"])
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.processingFormat.sampleRate * 6))!
        try file.read(into: input)
        let audio = LiveAudioBuffer()
        audio.reset(at: 100)
        audio.append(try LivePCMConverter().samples(from: input), source: .system, at: 100)
        let snapshot = try #require(audio.window(startSeconds: 0, durationSeconds: 5))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("live-whisper-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try snapshot.writeWAV(to: url)
        let text = try await WhisperTranscriber.shared.transcribeChunk(wavURL: url)
        #expect(!(text ?? "").isEmpty)
    }

    @Test func combinesSourcesAtCaptureTimestampsAndHandlesOneSource() throws {
        let audio = LiveAudioBuffer()
        audio.reset(at: 100)
        audio.append([Float](repeating: 0.8, count: 16_000), source: .microphone, at: 100)
        #expect(audio.window(startSeconds: 0, durationSeconds: 2) == nil)
        #expect(try #require(audio.window(startSeconds: 0, durationSeconds: 1)).samples[0] == 0.8)
        audio.append([Float](repeating: 0.2, count: 8_000), source: .system, at: 100.5)
        let window = try #require(audio.window(startSeconds: 0, durationSeconds: 1))
        #expect(window.samples.count == 16_000)
        #expect(abs(window.samples[0] - 0.4) < 0.0001)
        #expect(abs(window.samples[8_000] - 0.5) < 0.0001)
        #expect(window.end == 1)
    }

    @Test func boundedHistorySkipsExpiredAudioAndResetClearsPreviousMeeting() throws {
        let audio = LiveAudioBuffer(retentionSeconds: 2)
        audio.reset(at: 100)
        for second in 0..<5 {
            audio.append([Float](repeating: Float(second) / 10, count: 16_000), source: .system, at: 100 + Double(second))
        }
        let window = try #require(audio.window(startSeconds: 0, durationSeconds: 1))
        #expect(window.start == 3)
        #expect(window.samples[0] == 0.3)
        audio.reportFailure("test")
        audio.reset(at: 200)
        #expect(audio.lastError == nil)
        #expect(audio.window(startSeconds: 0, durationSeconds: 1) == nil)
    }

    @Test func snapshotIsReadableBeforeCaptureEndsAndSupportsOverlap() throws {
        let audio = LiveAudioBuffer()
        audio.reset(at: 100)
        audio.append([Float](repeating: 0.25, count: 96_000), source: .microphone, at: 100)
        let window = try #require(audio.window(startSeconds: 0, durationSeconds: 5))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("live-test-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try window.writeWAV(to: url)
        // Capture keeps accepting audio while the completed snapshot is decoded.
        audio.append([Float](repeating: 0.5, count: 64_000), source: .microphone, at: 106)
        let file = try AVAudioFile(forReading: url)
        #expect(file.fileFormat.sampleRate == 16_000)
        #expect(file.length == 80_000)
        let decoded = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 80_000)!
        try file.read(into: decoded)
        #expect(decoded.floatChannelData![0][0] == 0.25)
        let next = try #require(audio.window(startSeconds: 3.8, durationSeconds: 5))
        #expect(next.start == 3.8)
        #expect(next.samples[0] == 0.25)
        #expect(next.samples.last == 0.5)
    }

    @Test func resamplesDeviceAudioIntoWhisperFormat() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000)!
        input.frameLength = input.frameCapacity
        for channel in 0..<2 {
            for frame in 0..<48_000 { input.floatChannelData![channel][frame] = 0.25 }
        }
        let samples = try LivePCMConverter().samples(from: input)
        #expect(samples.count > 15_000 && samples.count <= 16_000)
        #expect(abs(samples[samples.count / 2] - 0.25) < 0.01)
    }
}
