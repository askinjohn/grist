import Foundation

/// Rolling live transcription while a meeting is recording.
/// Writes completed PCM snapshots, runs whisper.cpp, and appends text.
@MainActor
final class LiveTranscriptionService: ObservableObject {
    static let shared = LiveTranscriptionService()

    @Published private(set) var liveText: String = ""
    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String = ""
    @Published private(set) var isProcessingChunk = false

    @Published private(set) var lagSeconds: Double = 0
    private let intervalSeconds: TimeInterval = 0.25
    private var cadence = LiveTranscriptCadence()
    private var retryAfter: TimeInterval = 0

    private var meetingId: String?
    private var timer: Timer?
    private var busy = false
    private var generation = UUID()
    private var lastWindowAt = ProcessInfo.processInfo.systemUptime
    private var silentChunkCount = 0
    private let transcriber = WhisperTranscriber.shared

    private init() {}

    func start(meetingId: String) {
        stop()
        liveText = ""
        lastError = ""
        RecordingStatus.shared.setLiveTranscript("")
        guard UserDefaults.standard.object(forKey: "liveTranscriptionEnabled") as? Bool ?? true else {
            lastError = "Live transcription is turned off. Transcription will run after recording stops."
            QuernLog.log("[LiveTranscript] disabled in settings")
            return
        }
        guard transcriber.isAvailable else {
            lastError = "Whisper not available"
            QuernLog.log("[LiveTranscript] whisper unavailable")
            return
        }

        self.meetingId = meetingId
        cadence.reset()
        retryAfter = 0
        lagSeconds = 0
        lastWindowAt = ProcessInfo.processInfo.systemUptime
        silentChunkCount = 0
        isRunning = true

        // First chunk after enough audio has been captured
        timer = Timer.scheduledTimer(withTimeInterval: intervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.tick()
            }
        }
        QuernLog.log("[LiveTranscript] started meeting=\(meetingId)")
    }

    func stop() {
        generation = UUID()
        timer?.invalidate()
        timer = nil
        isRunning = false
        isProcessingChunk = false
        busy = false
        meetingId = nil
        QuernLog.log("[LiveTranscript] stopped")
    }

    func resetText() {
        liveText = ""
        cadence.reset()
        retryAfter = 0
        lagSeconds = 0
        RecordingStatus.shared.setLiveTranscript("")
    }

    private func tick() async {
        guard isRunning, !busy, ProcessInfo.processInfo.systemUptime >= retryAfter, let meetingId else { return }
        let run = generation
        let audio = AudioRecorder.shared.liveAudio
        if let error = audio.lastError, error != lastError { lastError = error }
        guard let window = audio.window(startSeconds: cadence.nextStart, durationSeconds: cadence.windowSeconds) else {
            if lastError.isEmpty, ProcessInfo.processInfo.systemUptime - lastWindowAt > 15 {
                lastError = "Live audio is unavailable. Final transcription will run after recording stops."
            }
            return
        }
        busy = true
        isProcessingChunk = true
        defer {
            if generation == run {
                busy = false
                isProcessingChunk = false
            }
        }
        let folder = AudioRecorder.shared.getMeetingFolder(meetingId: meetingId)
        lastWindowAt = ProcessInfo.processInfo.systemUptime
        // Unique paths isolate an old in-flight recognizer from a newly started session.
        let chunkURL = folder.appendingPathComponent("live-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: chunkURL) }
        let recognizedText: String?
        let began = ProcessInfo.processInfo.systemUptime
        do {
            let power = window.samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(window.samples.count)
            if power < 0.000001 { recognizedText = nil }
            else {
                try window.writeWAV(to: chunkURL)
                recognizedText = try await transcriber.transcribeChunk(wavURL: chunkURL, preferFastModel: true)
            }
        } catch {
            guard generation == run else { return }
            retryAfter = ProcessInfo.processInfo.systemUptime + 4
            lastError = "Live transcription failed: \(error.localizedDescription). Audio is still being saved."
            QuernLog.log("[LiveTranscript] chunk failed: \(error.localizedDescription)")
            return
        }
        guard generation == run, isRunning else { return }
        lastError = audio.lastError ?? ""
        lagSeconds = max(0, audio.latestSeconds - window.end)
        if let recognizedText = recognizedText.flatMap(LiveTranscriptText.speechOnly) {
            silentChunkCount = 0
            appendDeduped(recognizedText)
            let duration = ProcessInfo.processInfo.systemUptime - began
            QuernLog.log(String(format: "[LiveTranscript] window=%.2f–%.2f processing=%.2fs lag=%.2fs", window.start, window.end, duration, lagSeconds))
            let draftURL = folder.appendingPathComponent("live-draft.txt")
            do {
                try liveText.write(to: draftURL, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: draftURL.path)
            } catch {
                QuernLog.log("[LiveTranscript] could not save live draft")
            }
        } else {
            silentChunkCount += 1
            if silentChunkCount == 1 || silentChunkCount.isMultiple(of: 15) {
                QuernLog.log("[LiveTranscript] no speech recognized in extracted audio (chunks=\(silentChunkCount))")
            }
        }
        // Silence is a valid chunk: move forward so later speech is reached.
        cadence.consumed(start: window.start, end: window.end)
    }

    private func appendDeduped(_ incoming: String) {
        liveText = LiveTranscriptText.merging(liveText, with: incoming)
        RecordingStatus.shared.setLiveTranscript(liveText)
    }
}
