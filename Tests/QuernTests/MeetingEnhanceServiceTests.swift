import Foundation
import Testing
@testable import quern

@MainActor
struct MeetingEnhanceServiceTests {
    private func meeting() -> Meeting {
        Meeting(id: UUID().uuidString, title: "Untitled meeting", timestamp: 0,
                manualNotes: "Original notes", transcript: "Original transcript",
                summary: "Old summary", template: "Standard Summary")
    }

    @Test func completionPreservesEditsMadeDuringGeneration() async throws {
        let db = Database(path: ":memory:")
        let original = meeting()
        db.saveMeeting(original)
        let service = MeetingEnhanceService(
            database: db,
            generate: { request, transcript, language, _ in
                #expect(transcript == original.transcript)
                #expect(request.notes == original.manualNotes)
                #expect(language == nil)
                db.modifyMeeting(id: original.id) {
                    $0.manualNotes = "Edited while generating"
                    $0.title = "User title"
                    $0.groupName = "New folder"
                }
                return .init(title: "AI title", summary: "New summary")
            }, pauseIndexing: {}, resumeIndexing: {}, index: { _ in }
        )
        let result = try await service.enhance(.init(
            meeting: original, template: original.template, customPrompt: nil,
            model: "test", translateAudio: false
        ))
        #expect(result.summary == "New summary")
        #expect(result.manualNotes == "Edited while generating")
        #expect(result.title == "User title")
        #expect(result.groupName == "New folder")
    }

    @Test func failedGenerationKeepsOldSummaryAndResumesIndexing() async {
        let db = Database(path: ":memory:")
        let original = meeting()
        db.saveMeeting(original)
        var paused = false
        var resumed = false
        let service = MeetingEnhanceService(
            database: db, generate: { _, _, _, _ in throw URLError(.timedOut) },
            pauseIndexing: { paused = true }, resumeIndexing: { resumed = true },
            index: { _ in Issue.record("Failed generation must not index a result") }
        )
        do {
            _ = try await service.enhance(.init(meeting: original, template: original.template,
                                                customPrompt: nil, model: "test", translateAudio: false))
            Issue.record("Expected generation to fail")
        } catch {}
        #expect(paused && resumed)
        #expect(db.getMeeting(id: original.id)?.summary == "Old summary")
    }

    @Test func deletedItemIsNotRecreatedByCompletion() async {
        let db = Database(path: ":memory:")
        let original = meeting()
        db.saveMeeting(original)
        let service = MeetingEnhanceService(
            database: db,
            generate: { _, _, _, _ in
                db.softDeleteMeeting(id: original.id)
                return .init(title: nil, summary: "Must not save")
            }, pauseIndexing: {}, resumeIndexing: {},
            index: { _ in Issue.record("Deleted item must not be indexed") }
        )
        do {
            _ = try await service.enhance(.init(meeting: original, template: original.template,
                                                customPrompt: nil, model: "test", translateAudio: false))
            Issue.record("Expected save to reject a deleted item")
        } catch {}
        #expect(db.getMeeting(id: original.id)?.isDeleted == true)
        #expect(db.getMeeting(id: original.id)?.summary == "Old summary")
    }

    @Test func translationFailureFallsBackWithoutReplacingSource() async throws {
        let db = Database(path: ":memory:")
        let original = meeting()
        db.saveMeeting(original)
        let service = MeetingEnhanceService(
            database: db, translate: { _ in nil },
            generate: { _, transcript, language, _ in
                #expect(transcript == original.transcript)
                #expect(language == nil)
                return .init(title: nil, summary: "Summary")
            }, pauseIndexing: {}, resumeIndexing: {}, index: { _ in }
        )
        let result = try await service.enhance(.init(meeting: original, template: original.template,
                                                     customPrompt: nil, model: "test", translateAudio: true))
        #expect(result.transcript == original.transcript)
    }
}
