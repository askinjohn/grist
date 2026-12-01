import Combine
import Foundation

/// The recording lifecycle belongs to the app, never to the currently selected screen.
@MainActor
final class RecordingSession: ObservableObject {
    static let shared = RecordingSession(database: .shared)

    enum Phase: Equatable {
        case idle
        case preparing(String)
        case recording(String)
        case transcribing(String)

        var meetingID: String? {
            switch self {
            case .idle: nil
            case .preparing(let id), .recording(let id), .transcribing(let id): id
            }
        }
    }

    struct Completion: Identifiable {
        let id = UUID()
        let meeting: Meeting?
        let succeeded: Bool
        let isRetry: Bool
        let message: String
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var elapsedSeconds = 0
    @Published private(set) var title = ""
    @Published private(set) var message = ""
    @Published private(set) var failure: String?
    @Published private(set) var completion: Completion?
    @Published private(set) var isRetrying = false
    @Published private(set) var microphoneAvailable = false
    @Published private(set) var systemAudioAvailable = false

    var isRecording: Bool { if case .recording = phase { true } else { false } }
    var isPreparing: Bool { if case .preparing = phase { true } else { false } }
    var isTranscribing: Bool { if case .transcribing = phase { true } else { false } }
    var isBusy: Bool { phase != .idle }
    var meetingID: String? { phase.meetingID }

    private let database: Database
    private let capture: any RecordingAudioCapturing
    private let speech: any RecordingSpeechTranscribing
    private let live: any RecordingLiveTranscribing
    private let now: () -> Date
    private let synchronizeStatus: (Bool, Int) -> Void
    private let captureStarted: () -> Void
    private var startedAt: Date?
    private var timer: Timer?
    private var stopRequests: AnyCancellable?
    private var claimedCompletionID: UUID?

    init(database: Database, capture: any RecordingAudioCapturing = AudioRecorder.shared,
         speech: any RecordingSpeechTranscribing = WhisperTranscriber.shared,
         live: any RecordingLiveTranscribing = LiveTranscriptionService.shared,
         now: @escaping () -> Date = Date.init,
         synchronizeStatus: @escaping (Bool, Int) -> Void = { recording, seconds in
             if recording { RecordingStatus.shared.sync(isRecording: true, elapsedSeconds: seconds) }
             else { RecordingStatus.shared.markIdle() }
         },
         captureStarted: @escaping () -> Void = { MeetingDetector.shared.beginRecordingMonitor() }) {
        self.database = database
        self.capture = capture
        self.speech = speech
        self.live = live
        self.now = now
        self.synchronizeStatus = synchronizeStatus
        self.captureStarted = captureStarted
        stopRequests = NotificationCenter.default.publisher(for: .stopRecordingRequested).sink { [weak self] _ in
            Task { @MainActor in await self?.stop() }
        }
    }

    func start(meetingID: String) async {
        guard !PreviewLibrary.isEnabled else {
            failure = "Recording is unavailable in the sample library."
            return
        }
        guard !isBusy, let meeting = database.getMeeting(id: meetingID), !meeting.isDeleted else { return }
        failure = nil
        completion = nil
        isRetrying = false
        title = meeting.title
        elapsedSeconds = 0
        phase = .preparing(meetingID)
        message = "Preparing recording…"
        let preflight = await speech.preflightForRecording()
        guard case .ok = preflight else {
            failure = preflight.message ?? "Transcription is unavailable."
            message = ""
            phase = .idle
            return
        }
        do {
            try await capture.start(meetingId: meetingID)
            microphoneAvailable = capture.isCapturingMicrophone
            systemAudioAvailable = capture.isCapturingSystemAudio
            startedAt = now()
            phase = .recording(meetingID)
            message = systemAudioAvailable ? "" : "System audio is unavailable. Only microphone audio is being saved."
            live.start(meetingId: meetingID)
            synchronizeStatus(true, 0)
            captureStarted()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.updateElapsed() }
            }
        } catch {
            // A partially initialized capture must never keep running after a failed start.
            await capture.stop()
            live.stop()
            synchronizeStatus(false, 0)
            phase = .idle
            failure = error.localizedDescription
            message = ""
        }
    }

    func stop() async {
        guard case .recording(let id) = phase else { return }
        updateElapsed()
        let duration = elapsedSeconds
        let draft = live.liveText
        phase = .transcribing(id)
        message = "Finishing transcript…"
        timer?.invalidate()
        timer = nil
        live.stop()
        synchronizeStatus(false, 0)
        await capture.stop()
        // Save duration and the live draft before the final model runs. A failed pass keeps both.
        _ = database.modifyMeeting(id: id) {
            $0.durationSeconds = max($0.durationSeconds, duration)
            if $0.transcript.isEmpty { $0.transcript = draft }
        }
        await finishTranscription(meetingID: id, isRetry: false)
    }

    func retry(meetingID: String) async {
        guard !isBusy, let meeting = database.getMeeting(id: meetingID), !meeting.isDeleted else { return }
        failure = nil
        completion = nil
        isRetrying = true
        title = meeting.title
        phase = .transcribing(meetingID)
        message = "Transcribing saved audio…"
        await finishTranscription(meetingID: meetingID, isRetry: true)
    }

    func dismissFailure() { failure = nil }

    /// Multiple windows may display a result, but only one may initiate optional AI work.
    func claimPostProcessing(completionID: UUID) -> Bool {
        guard let completion, completion.id == completionID, completion.succeeded,
              !completion.isRetry, claimedCompletionID != completionID else { return false }
        claimedCompletionID = completionID
        return true
    }

    /// Called by application termination, so quitting waits for capture finalization and saving.
    func finishBeforeQuit() async {
        while isPreparing { try? await Task.sleep(for: .milliseconds(100)) }
        if isRecording { await stop() }
        while isTranscribing { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func updateElapsed() {
        guard isRecording, let startedAt else { return }
        elapsedSeconds = max(0, Int(now().timeIntervalSince(startedAt)))
        microphoneAvailable = capture.isCapturingMicrophone
        systemAudioAvailable = capture.isCapturingSystemAudio
        synchronizeStatus(true, elapsedSeconds)
    }

    private func finishTranscription(meetingID: String, isRetry: Bool) async {
        let text = await speech.transcribe(meetingId: meetingID)
        let succeeded = !text.hasPrefix("[Error") && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let updated = database.modifyMeeting(id: meetingID) {
            if succeeded { $0.transcript = text }
        }
        let saved = succeeded && updated != nil
        message = saved ? "Transcript saved" : "Audio saved. Transcription could not finish. Retry from the Audio menu."
        if updated == nil { message = "Audio saved. The library item is no longer available." }
        failure = saved ? nil : message
        synchronizeStatus(false, 0)
        phase = .idle
        startedAt = nil
        completion = Completion(meeting: updated, succeeded: saved, isRetry: isRetry, message: message)
        QuernLog.log("[RecordingSession] final pass completed; transcriptSaved=\(saved)")
    }
}

// Three concrete roles keep lifecycle tests independent of audio hardware and model downloads.
@MainActor protocol RecordingAudioCapturing {
    var isCapturingMicrophone: Bool { get }
    var isCapturingSystemAudio: Bool { get }
    func start(meetingId: String) async throws
    func stop() async
}

@MainActor protocol RecordingSpeechTranscribing {
    func preflightForRecording() async -> WhisperTranscriber.PreflightResult
    func transcribe(meetingId: String) async -> String
}

@MainActor protocol RecordingLiveTranscribing {
    var liveText: String { get }
    func start(meetingId: String)
    func stop()
}

extension AudioRecorder: RecordingAudioCapturing {}
extension WhisperTranscriber: RecordingSpeechTranscribing {}
extension LiveTranscriptionService: RecordingLiveTranscribing {}
