import SwiftUI

/// View adapters only. Capture, timers, transcription, and persistence live in RecordingSession.
extension MainView {
    func showRecordingSession() {
        guard let id = recordingSession.meetingID, let meeting = db.getMeeting(id: id) else { return }
        searchText = ""
        focusedFolder = nil
        libraryFilter = .all
        selectedMeeting = meeting
        selectedTask = nil
        selectedTab = "transcript"
    }

    func toggleRecording() {
        if isRecording { stopRecording() }
        else if let id = selectedMeeting?.id { startRecording(meetingId: id) }
    }

    func startRecording(meetingId: String) {
        guard !recordingSession.isBusy else { return }
        selectedTab = "transcript"
        Task { await recordingSession.start(meetingID: meetingId) }
    }

    func stopRecording() {
        Task { await recordingSession.stop() }
    }

    func retryTranscription() {
        guard let id = selectedMeeting?.id else { return }
        Task { await recordingSession.retry(meetingID: id) }
    }

    func applyRecordingCompletion(_ result: RecordingSession.Completion) {
        statusMessage = result.message
        guard let meeting = result.meeting else { return }
        if selectedMeeting?.id == meeting.id { selectedMeeting = meeting }
        if let index = meetings.firstIndex(where: { $0.id == meeting.id }) { meetings[index] = meeting }
        RAGEngine.shared.indexMeetingNow(meeting)
        guard result.succeeded, !result.isRetry, selectedMeeting?.id == meeting.id else { return }
        guard recordingSession.claimPostProcessing(completionID: result.id) else { return }
        if autoEnhance { runEnhance() }
        else { generateAutoTitle(force: false) }
    }
}
