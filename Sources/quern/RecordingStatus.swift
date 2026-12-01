import Foundation
import Combine

/// Shared recording / detection state for the menu bar extra (lives outside `MainView`).
@MainActor
final class RecordingStatus: ObservableObject {
    static let shared = RecordingStatus()

    @Published private(set) var isRecording = false
    @Published private(set) var elapsedSeconds = 0
    /// When a call is detected and we're waiting on the user (prompt mode).
    @Published private(set) var detectedMeetingApp: String = ""
    @Published private(set) var detectedMeetingDetail: String = ""
    /// Rolling live ASR text while recording (cleared when UI takes the final transcript).
    @Published private(set) var liveTranscript: String = ""

    private init() {}

    var hasDetectedMeeting: Bool {
        !detectedMeetingApp.isEmpty && !isRecording
    }

    func sync(isRecording: Bool, elapsedSeconds: Int) {
        let recordingChanged = self.isRecording != isRecording
        if self.isRecording != isRecording {
            self.isRecording = isRecording
        }
        if self.elapsedSeconds != elapsedSeconds {
            self.elapsedSeconds = elapsedSeconds
        }
        if isRecording {
            clearDetectedMeeting()
            if recordingChanged { MeetingPromptController.shared.startRecordingReminders() }
        } else if recordingChanged {
            MeetingPromptController.shared.stopRecordingReminders()
        }
        // When not recording, keep last live text until UI clears / final transcript lands.
    }

    /// Reset the menu-bar projection after the app-owned session stops.
    func markIdle() {
        isRecording = false
        elapsedSeconds = 0
        clearLiveTranscript()
        MeetingPromptController.shared.stopRecordingReminders()
    }

    /// Menu-bar fallback uses the same lifecycle as the main window, including saving the transcript.
    func forceStopHardwareAndChrome() {
        Task { await RecordingSession.shared.stop() }
    }

    func setDetectedMeeting(appName: String, detail: String) {
        detectedMeetingApp = appName
        detectedMeetingDetail = detail
    }

    func clearDetectedMeeting() {
        detectedMeetingApp = ""
        detectedMeetingDetail = ""
    }

    func setLiveTranscript(_ text: String) {
        if liveTranscript != text {
            liveTranscript = text
        }
    }

    func clearLiveTranscript() {
        liveTranscript = ""
    }

    var formattedElapsed: String {
        String(format: "%02d:%02d", elapsedSeconds / 60, elapsedSeconds % 60)
    }
}

extension Notification.Name {
    static let stopRecordingRequested = Notification.Name("stopRecordingRequested")
    static let showQuernWindowRequested = Notification.Name("showQuernWindowRequested")
}
