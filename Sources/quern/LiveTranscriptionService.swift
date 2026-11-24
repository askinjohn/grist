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

    /// Seconds between chunk attempts.
    var intervalSeconds: TimeInterval = 4
    /// Audio window length sent to Whisper.
    var windowSeconds: Double = 5
    /// Overlap so words at boundaries are less likely to be lost (deduped on append).
    var overlapSeconds: Double = 1.2

    private var meetingId: String?
    private var timer: Timer?
    private var nextStart: Double = 0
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
        nextStart = 0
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
        nextStart = 0
        RecordingStatus.shared.setLiveTranscript("")
    }

    private func tick() async {
        guard isRunning, !busy, let meetingId else { return }
        let run = generation
        busy = true
        isProcessingChunk = true
        defer {
            if generation == run {
                busy = false
                isProcessingChunk = false
            }
        }

        let folder = AudioRecorder.shared.getMeetingFolder(meetingId: meetingId)
        let audio = AudioRecorder.shared.liveAudio
        if let error = audio.lastError {
            lastError = error
        }
        guard let window = audio.window(startSeconds: nextStart, durationSeconds: windowSeconds) else {
            if lastError.isEmpty, ProcessInfo.processInfo.systemUptime - lastWindowAt > 15 {
                lastError = "Live audio is unavailable. Final transcription will run after recording stops."
            }
            return
        }
        lastWindowAt = ProcessInfo.processInfo.systemUptime
        // Unique paths isolate an old in-flight recognizer from a newly started session.
        let chunkURL = folder.appendingPathComponent("live-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: chunkURL) }
        let recognizedText: String?
        do {
            try window.writeWAV(to: chunkURL)
            recognizedText = try await transcriber.transcribeChunk(wavURL: chunkURL, preferFastModel: true)
        } catch {
            guard generation == run else { return }
            lastError = "Live transcription failed: \(error.localizedDescription). Audio is still being saved."
            QuernLog.log("[LiveTranscript] chunk failed: \(error.localizedDescription)")
            return
        }
        guard generation == run, isRunning else { return }
        lastError = audio.lastError ?? ""
        if let recognizedText {
            silentChunkCount = 0
            appendDeduped(recognizedText)
            QuernLog.log("[LiveTranscript] speech recognized in live chunk")
        } else {
            silentChunkCount += 1
            if silentChunkCount == 1 || silentChunkCount.isMultiple(of: 15) {
                QuernLog.log("[LiveTranscript] no speech recognized in extracted audio (chunks=\(silentChunkCount))")
            }
        }
        // Silence is a valid chunk: move forward so later speech is reached.
        nextStart = max(window.start + 0.1, window.end - overlapSeconds)
    }

    private func appendDeduped(_ incoming: String) {
        let piece = incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !piece.isEmpty else { return }

        if liveText.isEmpty {
            liveText = piece
        } else if liveText.hasSuffix(piece) {
            // exact duplicate tail
        } else if piece.hasPrefix(String(liveText.suffix(min(40, liveText.count)))) {
            // chunk overlaps existing tail — take only the new suffix
            let overlap = String(liveText.suffix(min(80, liveText.count)))
            if let range = piece.range(of: overlap) {
                let rest = String(piece[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !rest.isEmpty {
                    liveText += " " + rest
                }
            } else {
                liveText += " " + piece
            }
        } else {
            // Fuzzy: if last ~12 words appear at start of piece, strip them
            let tailWords = liveText.split(separator: " ").suffix(12).joined(separator: " ")
            if !tailWords.isEmpty, piece.lowercased().hasPrefix(tailWords.lowercased()) {
                let rest = String(piece.dropFirst(tailWords.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !rest.isEmpty { liveText += " " + rest }
            } else {
                liveText += "\n" + piece
            }
        }

        RecordingStatus.shared.setLiveTranscript(liveText)
    }
}
