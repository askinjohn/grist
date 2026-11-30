import Foundation
import SQLite3
import Testing
@testable import quern

@MainActor
@Suite(.serialized)
struct RecordingSessionTests {
    final class Capture: RecordingAudioCapturing {
        var isCapturingMicrophone = false
        var isCapturingSystemAudio = false
        var starts: [String] = []
        var stops = 0
        var failStart = false
        func start(meetingId: String) async throws {
            starts.append(meetingId)
            isCapturingMicrophone = true
            if failStart { throw CocoaError(.fileWriteUnknown) }
            isCapturingSystemAudio = true
        }
        func stop() async { stops += 1; isCapturingMicrophone = false; isCapturingSystemAudio = false }
    }

    final class Speech: RecordingSpeechTranscribing {
        var preflight: WhisperTranscriber.PreflightResult = .ok
        var text = "Final transcript"
        var ids: [String] = []
        var pause: (() async -> Void)?
        func preflightForRecording() async -> WhisperTranscriber.PreflightResult { preflight }
        func transcribe(meetingId: String) async -> String {
            ids.append(meetingId)
            if let pause { await pause() }
            return text
        }
    }

    final class Live: RecordingLiveTranscribing {
        var liveText = ""
        var stops = 0
        func start(meetingId: String) { liveText = "" }
        func stop() { stops += 1 }
    }

    final class Clock { var date = Date(timeIntervalSince1970: 100) }

    @MainActor final class Gate {
        var continuation: CheckedContinuation<Void, Never>?
        func wait() async { await withCheckedContinuation { continuation = $0 } }
        func open() { continuation?.resume(); continuation = nil }
    }

    @MainActor struct Fixture {
        let database = Database(path: ":memory:")
        let capture = Capture()
        let speech = Speech()
        let live = Live()
        let clock = Clock()
        let first = Meeting(id: "first", title: "First", timestamp: 1, manualNotes: "Original notes", transcript: "", summary: "", template: "Standard Summary")
        let other = Meeting(id: "other", title: "Other", timestamp: 2, manualNotes: "Other notes", transcript: "Other transcript", summary: "", template: "Standard Summary")

        func session() -> RecordingSession {
            database.saveMeeting(first)
            database.saveMeeting(other)
            return RecordingSession(database: database, capture: capture, speech: speech, live: live,
                                    now: { clock.date }, synchronizeStatus: { _, _ in }, captureStarted: {})
        }
    }

    @Test func captureKeepsItsIdentityAndSavesBeforeCompleting() async throws {
        let f = Fixture()
        defer { sqlite3_close(f.database.db) }
        let session = f.session()
        await session.start(meetingID: f.first.id)
        await session.start(meetingID: f.other.id)
        #expect(f.capture.starts == [f.first.id])
        #expect(session.phase == .recording(f.first.id))
        f.clock.date.addTimeInterval(45)
        session.updateElapsed()
        #expect(session.elapsedSeconds == 45)
        _ = f.database.modifyMeeting(id: f.first.id) { $0.manualNotes = "Notes edited during recording" }
        await session.stop()
        await session.stop()
        let saved = try #require(f.database.getMeeting(id: f.first.id))
        #expect(saved.transcript == "Final transcript")
        #expect(saved.manualNotes == "Notes edited during recording")
        #expect(saved.durationSeconds == 45)
        #expect(f.database.getMeeting(id: f.other.id) == f.other)
        #expect(f.speech.ids == [f.first.id])
        #expect(f.capture.stops == 1)
        #expect(session.phase == .idle)
        #expect(session.completion?.succeeded == true)
        let id = try #require(session.completion?.id)
        #expect(session.claimPostProcessing(completionID: id))
        #expect(!session.claimPostProcessing(completionID: id))
    }

    @Test func failedPreflightDoesNotStartHardware() async {
        let f = Fixture()
        defer { sqlite3_close(f.database.db) }
        let session = f.session()
        f.speech.preflight = .failed("Model unavailable")
        await session.start(meetingID: f.first.id)
        #expect(session.phase == .idle)
        #expect(session.failure == "Model unavailable")
        #expect(f.capture.starts.isEmpty)
    }

    @Test func partialStartFailureStopsHardware() async {
        let f = Fixture()
        defer { sqlite3_close(f.database.db) }
        let session = f.session()
        f.capture.failStart = true
        await session.start(meetingID: f.first.id)
        #expect(!session.isBusy)
        #expect(f.capture.stops == 1)
        #expect(!f.capture.isCapturingMicrophone)
        #expect(session.failure != nil)
    }

    @Test(arguments: ["", "Previous saved transcript"])
    func failedFinalPassPreservesTheBestAvailableText(previous: String) async {
        let f = Fixture()
        defer { sqlite3_close(f.database.db) }
        let session = f.session()
        _ = f.database.modifyMeeting(id: f.first.id) { $0.transcript = previous }
        await session.start(meetingID: f.first.id)
        f.live.liveText = "Live draft survives"
        f.speech.text = "[Error: model failed]"
        f.clock.date.addTimeInterval(20)
        await session.stop()
        #expect(f.database.getMeeting(id: f.first.id)?.transcript == (previous.isEmpty ? "Live draft survives" : previous))
        #expect(f.database.getMeeting(id: f.first.id)?.durationSeconds == 20)
        #expect(session.completion?.succeeded == false)
        #expect(session.failure != nil)
    }

    @Test func quittingWaitsForTheSavedTranscriptAndRetryDoesNotRecord() async {
        let f = Fixture()
        defer { sqlite3_close(f.database.db) }
        let session = f.session()
        await session.start(meetingID: f.first.id)
        await session.finishBeforeQuit()
        #expect(session.phase == .idle)
        #expect(f.database.getMeeting(id: f.first.id)?.transcript == "Final transcript")
        f.speech.text = "Retried transcript"
        await session.retry(meetingID: f.first.id)
        #expect(f.capture.starts.count == 1)
        #expect(f.database.getMeeting(id: f.first.id)?.transcript == "Retried transcript")
        #expect(session.completion?.isRetry == true)
    }

    @Test func deletedRecordingIsNotResurrectedByFinalPass() async {
        let f = Fixture()
        defer { sqlite3_close(f.database.db) }
        let session = f.session()
        await session.start(meetingID: f.first.id)
        f.database.softDeleteMeeting(id: f.first.id)
        await session.stop()
        #expect(f.database.getMeeting(id: f.first.id)?.isDeleted == true)
        #expect(session.completion?.meeting == nil)
        #expect(session.completion?.succeeded == false)
    }

    @Test func editsMadeWhileTheModelRunsArePreservedAndSecondStopIsIgnored() async {
        let f = Fixture()
        defer { sqlite3_close(f.database.db) }
        let session = f.session()
        let gate = Gate()
        f.speech.pause = { await gate.wait() }
        await session.start(meetingID: f.first.id)
        let finishing = Task { await session.stop() }
        while gate.continuation == nil { await Task.yield() }
        #expect(session.phase == .transcribing(f.first.id))
        _ = f.database.modifyMeeting(id: f.first.id) { $0.manualNotes = "Edited while the model was running" }
        await session.start(meetingID: f.other.id)
        await session.stop()
        gate.open()
        await finishing.value
        #expect(f.capture.starts == [f.first.id])
        #expect(f.capture.stops == 1)
        #expect(f.database.getMeeting(id: f.first.id)?.manualNotes == "Edited while the model was running")
        #expect(f.database.getMeeting(id: f.first.id)?.transcript == "Final transcript")
        #expect(f.database.getMeeting(id: f.other.id) == f.other)
    }

    @Test func newStartClearsOldCompletionBeforePreflightFailure() async {
        let f = Fixture()
        defer { sqlite3_close(f.database.db) }
        let session = f.session()
        await session.start(meetingID: f.first.id)
        await session.stop()
        #expect(session.completion != nil)
        f.speech.preflight = .failed("Unavailable")
        await session.start(meetingID: f.other.id)
        #expect(session.completion == nil)
        #expect(session.failure == "Unavailable")
    }

    @Test func stopNotificationDoesNotRequireAMountedWindow() async {
        let f = Fixture()
        defer { sqlite3_close(f.database.db) }
        let session = f.session()
        await session.start(meetingID: f.first.id)
        NotificationCenter.default.post(name: .stopRecordingRequested, object: nil)
        while session.isBusy { await Task.yield() }
        #expect(f.capture.stops == 1)
        #expect(f.database.getMeeting(id: f.first.id)?.transcript == "Final transcript")
    }
}
