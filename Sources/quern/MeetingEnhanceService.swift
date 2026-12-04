import Foundation

/// Application-level Enhance workflow, shared by manual and automatic entry points.
/// Views choose options and render progress; this service owns processing and persistence.
@MainActor
final class MeetingEnhanceService {
    static let shared = MeetingEnhanceService(database: .shared)

    struct Request {
        let meetingID: String
        let transcript: String
        let notes: String
        let template: String
        let customPrompt: String?
        let model: String
        let translateAudio: Bool
        let applyTitle: Bool

        init(meeting: Meeting, template: String, customPrompt: String?, model: String, translateAudio: Bool) {
            meetingID = meeting.id
            let hasTranscript = !meeting.transcript.isEmpty && !meeting.transcript.hasPrefix("[Error")
            transcript = hasTranscript ? meeting.transcript : meeting.manualNotes
            notes = hasTranscript ? meeting.manualNotes : ""
            self.template = (template == "Note" || template.isEmpty) ? "Standard Summary" : template
            self.customPrompt = customPrompt
            self.model = model
            self.translateAudio = translateAudio && hasTranscript && !meeting.isNoteType
            applyTitle = meeting.isPlaceholderTitle
        }
    }

    enum Failure: LocalizedError {
        case emptySource, emptyModel, unavailableMeeting
        var errorDescription: String? {
            switch self {
            case .emptySource: "Add notes or a transcript before enhancing."
            case .emptyModel: "Choose an AI model first."
            case .unavailableMeeting: "Could not save summary; item may have been deleted."
            }
        }
    }

    typealias Progress = @Sendable (String) -> Void
    typealias Generate = (Request, String, String?, Progress?) async throws -> OllamaClient.EnhanceResult

    private let database: Database
    private let translate: (String) async -> String?
    private let generate: Generate
    private let pauseIndexing: () -> Void
    private let resumeIndexing: () -> Void
    private let index: (Meeting) -> Void
    private var activeRuns = 0

    init(
        database: Database,
        translate: @escaping (String) async -> String? = { await WhisperTranscriber.shared.translateSavedAudioForEnhance(meetingID: $0) },
        generate: @escaping Generate = { request, transcript, language, progress in
            try await OllamaClient.shared.enhance(
                transcript: transcript, notes: request.notes, template: request.template,
                customPrompt: request.customPrompt, model: request.model,
                outputLanguage: language, onProgress: progress
            )
        },
        pauseIndexing: @escaping () -> Void = { RAGEngine.shared.pauseIndexingForEnhance() },
        resumeIndexing: @escaping () -> Void = { RAGEngine.shared.resumeIndexingAfterEnhance() },
        index: @escaping (Meeting) -> Void = { RAGEngine.shared.indexMeetingNow($0) }
    ) {
        self.database = database
        self.translate = translate
        self.generate = generate
        self.pauseIndexing = pauseIndexing
        self.resumeIndexing = resumeIndexing
        self.index = index
    }

    func enhance(_ request: Request, onProgress: Progress? = nil) async throws -> Meeting {
        guard !request.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.emptySource }
        guard !request.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.emptyModel }
        guard let meeting = database.getMeeting(id: request.meetingID), !meeting.isDeleted else { throw Failure.unavailableMeeting }

        if activeRuns == 0 { pauseIndexing() }
        activeRuns += 1
        defer {
            activeRuns -= 1
            if activeRuns == 0 { resumeIndexing() }
        }

        var transcript = request.transcript
        var language: String?
        if request.translateAudio {
            onProgress?("Translating audio to English…")
            if let translated = await translate(request.meetingID) {
                transcript = translated
                language = "English"
            } else {
                onProgress?("Translation unavailable · using original transcript")
            }
        }
        let result = try await generate(request, transcript, language, onProgress)
        try Task.checkCancellation()
        guard let updated = database.modifyMeeting(id: request.meetingID, { current in
            current.summary = result.summary
            if request.applyTitle, current.isPlaceholderTitle, let title = result.title, !title.isEmpty {
                current.title = title
            }
        }) else { throw Failure.unavailableMeeting }
        index(updated)
        return updated
    }
}
