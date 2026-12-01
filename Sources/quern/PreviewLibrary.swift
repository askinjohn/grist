import Foundation

/// Opt-in development library. It never copies or opens the user's production library.
enum PreviewLibrary {
    enum Screen { case today, library, meeting, meetingChat, note, transcript }
    static var directory: URL? {
        // A separately packaged preview must fail closed even if Launch Services drops its environment.
        if Bundle.main.bundleIdentifier == "com.quern.preview" {
            let path = Bundle.main.object(forInfoDictionaryKey: "QuernPreviewDirectory") as? String
            if let path, path.hasPrefix("/") { return URL(fileURLWithPath: path, isDirectory: true) }
            return FileManager.default.temporaryDirectory.appendingPathComponent("QuernPreview", isDirectory: true)
        }
        #if DEBUG
        guard let path = ProcessInfo.processInfo.environment["QUERN_PREVIEW_DIRECTORY"], path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
        #else
        return nil
        #endif
    }

    static var isEnabled: Bool { directory != nil }

    @MainActor static func seedIfNeeded() {
        guard isEnabled, Database.shared.fetchActiveMeetings().isEmpty else { return }
        let now = Date().timeIntervalSince1970
        let meetings: [Meeting] = [
            Meeting(id: "preview-planning", title: "Product planning", timestamp: now - 3600,
                    manualNotes: "## Next release\n\n- Make recording easier to follow\n- Keep the workspace focused\n- Review the onboarding flow\n\n## Decisions\n\nShip the smaller navigation changes first. Keep the existing integrations working.",
                    transcript: "**00:01 · Speaker 1**\n\nLet’s start with what people use every day: recording a meeting, writing a note, and finding it later.\n\n**00:14 · Speaker 2**\n\nAgreed. We should keep the interface calm and make the next action obvious.\n\n**00:27 · Speaker 1**\n\nI’ll review the recording flow. Can you check the library and onboarding before Friday?",
                    summary: "## Summary\n\nThe next release focuses on recording, writing, and finding notes.\n\n## Decisions\n\n- Ship the navigation improvements first.\n- Preserve existing integrations.\n\n## Action items\n\n- Review the recording flow.\n- Check the library and onboarding before Friday.",
                    template: "Standard Summary", groupName: "Product", durationSeconds: 1480),
            Meeting(id: "preview-note", title: "Ideas for a calmer workspace", timestamp: now - 7200,
                    manualNotes: "# Ideas for a calmer workspace\n\nA good tool should make the next step obvious.\n\n## Principles\n\n- Keep the content in focus.\n- Put common actions within reach.\n- Save work before moving on.\n\n## To explore\n\nA single place to find meetings, notes, and action items. A quiet interface that feels at home on the Mac.",
                    transcript: "", summary: "", template: "Note", groupName: "Product"),
            Meeting(id: "preview-weekly", title: "Weekly team sync", timestamp: now - 86400,
                    manualNotes: "Follow up on the launch checklist.", transcript: "We reviewed the launch checklist and agreed to check the remaining items on Friday.",
                    summary: "## Summary\n\nThe team reviewed progress on the launch checklist.", template: "Standard Summary", groupName: "Team", durationSeconds: 1260),
            Meeting(id: "preview-research", title: "Research notes", timestamp: now - 172800,
                    manualNotes: "## Questions\n\nHow can we make the first recording easier?\n\nWhat should be visible during a meeting?", transcript: "", summary: "", template: "Note")
        ]
        for meeting in meetings { Database.shared.saveMeeting(meeting) }
        Database.shared.saveFolder("Product")
        Database.shared.saveFolder("Team")
        Database.shared.saveTask(.manual(title: "Review the recording flow", source: meetings[0]))
        Database.shared.saveTask(.manual(title: "Check library navigation before Friday", source: meetings[0]))
    }
}
