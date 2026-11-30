import AVFoundation
import Foundation

/// Bounded, timestamped PCM shared by the two capture callbacks and the live reader.
/// Recording files remain independent; readers never open a file that is still being written.
final class LiveAudioBuffer: @unchecked Sendable {
    static let sampleRate = 16_000.0
    enum Source: Sendable { case microphone, system }
    struct Window: Sendable {
        let start: Double
        let end: Double
        let samples: [Float]

        func writeWAV(to url: URL) throws {
            let format = AVAudioFormat(standardFormatWithSampleRate: LiveAudioBuffer.sampleRate, channels: 1)!
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
            buffer.frameLength = buffer.frameCapacity
            samples.withUnsafeBufferPointer { input in
                buffer.floatChannelData![0].update(from: input.baseAddress!, count: input.count)
            }
            // Closing this local file finalizes its header before Whisper can read it.
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }
    }
    private struct Segment {
        let source: Source
        let start: Int
        let samples: [Float]
        var end: Int { start + samples.count }
    }
    private let lock = NSLock()
    private let capacity: Int
    private var segments: [Segment] = []
    private var origin = 0.0
    private var latestEnd = 0
    private var captureError: String?

    var lastError: String? { lock.withLock { captureError } }
    var latestSeconds: Double { lock.withLock { Double(latestEnd) / Self.sampleRate } }

    func reportFailure(_ message: String) {
        lock.withLock { captureError = message }
    }

    init(retentionSeconds: Double = 60) {
        capacity = Int(retentionSeconds * Self.sampleRate)
    }

    func reset(at hostSeconds: Double = ProcessInfo.processInfo.systemUptime) {
        lock.withLock {
            segments.removeAll()
            latestEnd = 0
            origin = hostSeconds
            captureError = nil
        }
    }

    func append(_ samples: [Float], source: Source, at hostSeconds: Double) {
        guard !samples.isEmpty else { return }
        lock.withLock {
            let offset = Int(((hostSeconds - origin) * Self.sampleRate).rounded())
            let skip = min(samples.count, max(0, -offset))
            guard skip < samples.count else { return }
            let kept = min(samples.count - skip, capacity)
            let segment = Segment(source: source, start: max(0, offset) + samples.count - skip - kept,
                                  samples: Array(samples.suffix(kept)))
            latestEnd = max(latestEnd, segment.end)
            segments.append(segment)
            segments.removeAll { $0.end <= latestEnd - capacity }
        }
    }

    func window(startSeconds: Double, durationSeconds: Double) -> Window? {
        lock.withLock {
            guard !segments.isEmpty else { return nil }
            let start = max(Int(startSeconds * Self.sampleRate), max(0, latestEnd - capacity))
            let end = start + Int(durationSeconds * Self.sampleRate)
            guard end > start, end <= latestEnd else { return nil }
            var mic = [Float](repeating: 0, count: end - start)
            var system = mic
            var hasMic = false
            var hasSystem = false
            for segment in segments {
                let lower = max(start, segment.start)
                let upper = min(end, segment.end)
                guard lower < upper else { continue }
                for frame in lower..<upper {
                    if segment.source == .microphone {
                        mic[frame - start] = segment.samples[frame - segment.start]
                        hasMic = true
                    } else {
                        system[frame - start] = segment.samples[frame - segment.start]
                        hasSystem = true
                    }
                }
            }
            let gain: Float = hasMic && hasSystem ? 0.5 : 1
            let mixed = zip(mic, system).map { min(1, max(-1, ($0 + $1) * gain)) }
            return Window(start: Double(start) / Self.sampleRate, end: Double(end) / Self.sampleRate, samples: mixed)
        }
    }
}

/// One microphone capture supplies both the saved AAC recording and live PCM.
final class MicrophoneCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var file: AVAudioFile?
    private let converter = LivePCMConverter()
    private let liveAudio: LiveAudioBuffer
    private(set) var failure: String?
    var isRunning: Bool { engine.isRunning && failure == nil }

    init(url: URL, liveAudio: LiveAudioBuffer) throws {
        self.liveAudio = liveAudio
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.fileReadUnknown) }
        file = try Self.makeRecordingFile(at: url, format: format)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, time in
            self?.receive(buffer, at: time)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            stop()
            throw error
        }
    }

    static func makeRecordingFile(at url: URL, format: AVAudioFormat) throws -> AVAudioFile {
        try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: Int(format.channelCount),
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    }

    private func receive(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime) {
        guard failure == nil else { return }
        do {
            try file?.write(from: buffer)
        } catch {
            failure = error.localizedDescription
            liveAudio.reportFailure("Microphone recording failed: \(error.localizedDescription)")
            QuernLog.log("[AudioRecorder] Microphone write failed: \(error.localizedDescription)")
            return
        }
        do {
            let hostSeconds = time.isHostTimeValid
                ? AVAudioTime.seconds(forHostTime: time.hostTime)
                : ProcessInfo.processInfo.systemUptime - Double(buffer.frameLength) / buffer.format.sampleRate
            liveAudio.append(try converter.samples(from: buffer), source: .microphone, at: hostSeconds)
        } catch {
            liveAudio.reportFailure("Live microphone audio conversion failed: \(error.localizedDescription)")
        }
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        file = nil
    }
}

/// Used only on its capture callback's serial queue.
final class LivePCMConverter: @unchecked Sendable {
    private var converter: AVAudioConverter?
    /// AVAudioConverter consumes this synchronously within convert(to:error:withInputFrom:).
    private final class Input: @unchecked Sendable {
        let buffer: AVAudioPCMBuffer
        var supplied = false
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
    }

    func samples(from buffer: AVAudioPCMBuffer) throws -> [Float] {
        let format = AVAudioFormat(standardFormatWithSampleRate: LiveAudioBuffer.sampleRate, channels: 1)!
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let converter else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate)) + 64
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)!
        let input = Input(buffer)
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            guard !input.supplied else { inputStatus.pointee = .noDataNow; return nil }
            input.supplied = true
            inputStatus.pointee = .haveData
            return input.buffer
        }
        if let error { throw error }
        guard status != .error else { throw CocoaError(.fileReadCorruptFile) }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }
}
