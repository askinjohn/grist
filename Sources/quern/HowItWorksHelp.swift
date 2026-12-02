import SwiftUI

/// Short, contextual explanations for Quern's pages and settings.
struct HowItWorksHelp: View {
    let title: String
    let points: [String]

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("How \(title) works")
        .accessibilityLabel("How \(title) works")
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                ForEach(points, id: \.self) { point in
                    HStack(alignment: .top, spacing: 8) {
                        Circle().fill(Color.accentColor).frame(width: 5, height: 5).padding(.top, 6)
                        Text(point).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
            .frame(width: 340, alignment: .leading)
        }
    }
}

enum QuernHelpContent {
    static func settings(_ tab: String) -> [String] {
        switch tab {
        case "Workflow": [
            "Live transcription uses local Whisper while you record. The final transcript runs after Stop with the engine selected here.",
            "FluidAudio is an optional on-device final pass with speaker labels. It does not power live captions or translate speech.",
            "Enhance creates the summary; task extraction can turn mentioned actions into editable tasks.",
            "Meeting detection watches the selected meeting apps and can prompt or start recording. Inactivity prompts ask before stopping.",
            "Open Quern at login controls whether macOS launches the app when you sign in."
        ]
        case "AI models": [
            "Each role routes one kind of work to a backend and model: chat, Ask everything, Enhance, titles, organization, task extraction, folder summaries, and embeddings.",
            "Local Ollama keeps model requests on this Mac. OpenAI-compatible backends send requests to the configured endpoint.",
            "Role table edits are drafts until Apply role table. The JSON editor writes the same ai-config.json file.",
            "Embeddings power semantic search. Rebuild the index after changing the embedding model."
        ]
        case "Templates": [
            "A template supplies instructions and format for Enhance; it changes how summaries are written, not which transcript engine runs.",
            "Select a template to edit its name and prompt. Save Changes stores edits; New template creates a separate option."
        ]
        case "Integrations": [
            "Obsidian exports Markdown into a local vault; Notion exports to pages or databases; Companion sync sends selected content to your configured sync server.",
            "Choose what content is included and whether export or sync happens after Enhance or save.",
            "Integration credentials are stored locally in Keychain where supported. Save applies the selected integration's settings."
        ]
        case "Search & data": [
            "Quern indexes passages from your library for Ask everything and semantic search. Keyword search remains available if embeddings are missing.",
            "Rebuild index recreates vectors using the configured embedding model; it does not remove your notes or recordings.",
            "Calendar access is read-only and adds upcoming events to Today. Disconnect removes calendar access from Quern."
        ]
        default: [
            "Read aloud uses the macOS system speech voices on this Mac; it does not send text to a cloud voice service.",
            "Choose an installed voice and adjust its speaking rate and pitch. Test voice plays a sample."
        ]
        }
    }

    static func page(_ title: String) -> [String] {
        switch title {
        case "Today": [
            "A daily dashboard for upcoming calendar events, open tasks, meetings recorded today, and recent notes.",
            "Calendar events appear only after you connect Calendar in Search & data settings; Quern reads but does not change them."
        ]
        case "Tasks": [
            "Tasks can be created manually or extracted from meeting content after Enhance.",
            "Open, Completed, and All change which tasks are shown. Open a task to edit its details or jump to its source meeting."
        ]
        case "Ask everything": [
            "Ask a question across your notes and meetings. Quern retrieves relevant library passages and includes source references in its answer.",
            "The Ask everything model is configured separately in Settings → AI models."
        ]
        case "Summary": [
            "Enhance uses the configured AI role and selected template to create a structured summary from the item's available content.",
            "For a recording, the final transcript is produced when recording stops; language translation is an optional Enhance setting."
        ]
        case "Notes": [
            "Write or edit your own notes here. Imported articles, captions, and attached text can be added to the same item.",
            "The content is saved with the item and can be used by Enhance and Chat."
        ]
        case "Transcript": [
            "Shows the transcript saved for this item. Live captions use Whisper; the selected final engine runs after recording stops.",
            "FluidAudio can add speaker labels where supported. Transcription does not itself translate speech."
        ]
        case "Chat": [
            "Ask about the open item. Quern uses that item's transcript, notes, and summary as context.",
            "Use Ask everything to search across the whole library instead."
        ]
        case "All items": [
            "Browse every active note and meeting, grouped by date. Use search or the sort menu to find items quickly.",
            "Drag an item to a folder or use its action menu to move, export, or delete it."
        ]
        case "Unfiled": [
            "Shows notes and meetings that are not assigned to a folder.",
            "Move an item into a folder by dragging it or using its action menu."
        ]
        case "Meetings": [
            "Shows recorded meetings and imported video or audio items, newest first by default.",
            "Open an item to view its summary, notes, transcript, and chat."
        ]
        case "Notes": [
            "Shows your notes, including notes created directly and imported reading material.",
            "Open a note to edit it, ask about its content, or view an available summary."
        ]
        case "Search": [
            "Searches saved item content across your library. Select a result to open the matching item.",
            "Semantic search uses the local search index when embeddings are configured; keyword search is the fallback."
        ]
        default: [
            "Browse saved items in this view. Use search to find text across your library and the sort menu to change item order.",
            "Folders group items for browsing and folder-level summaries. Unfiled shows items without a folder."
        ]
        }
    }
}
