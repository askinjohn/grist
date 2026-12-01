import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AVFoundation

extension MainView {
    func contextualChatLayout<Content: View>(for meeting: Meeting, @ViewBuilder content: @escaping () -> Content) -> some View {
        GeometryReader { geometry in
            if showsContextualChat && geometry.size.width >= 760 {
                HStack(spacing: 0) {
                    content().frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    contextualChatColumn(for: meeting).frame(width: 320)
                }
            } else if showsContextualChat {
                contextualChatColumn(for: meeting)
            } else {
                content()
            }
        }
    }

    func contextualChatColumn(for meeting: Meeting) -> some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Ask this \(meeting.kindLabel.lowercased())", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                    Text("Configured: \(AIConfigManager.shared.resolve(role: .chat).backend.type.label)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { showsContextualChat = false } label: {
                    Image(systemName: "xmark").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close chat")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(.bar)
            Divider()
            ChatView(scope: .item(meeting), selectedModel: AIConfigManager.shared.modelName(for: .chat),
                     customModelName: "", showsItemScope: false)
                .id("context-chat-\(meeting.id)")
        }
        .background(.background)
    }

    // MARK: - Detail

    @ViewBuilder
    var detailContent: some View {
        VStack(spacing: 0) {
            if let detection = meetingDetector.pendingPrompt, !isRecording {
                meetingDetectedBanner(detection)
            }
            if let quote = transcriptEvidenceQuery {
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text("Source passage").font(.headline); Spacer(); Button("Close") { transcriptEvidenceQuery = nil } }
                    Text(SearchEvidence.highlight(quote, query: searchText)).textSelection(.enabled).lineLimit(8)
                }.padding(14).background(Color.yellow.opacity(0.08))
            }
            Group {
                if selectedMeeting?.isNoteType == true {
                    noteDetailView
                } else {
                    meetingDetailView
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar { detailToolbar }
    }

    @ViewBuilder
    func meetingDetectedBanner(_ detection: MeetingDetector.Detection) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "video.fill")
                .font(.title3)
                .foregroundStyle(.purple)
                .frame(width: 34, height: 34)
                .background(Color.purple.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Meeting detected in \(detection.appName)")
                    .font(.subheadline.weight(.semibold))
                Text(detection.requiresConfirmation
                     ? "Your browser is using the microphone. Start a Quern meeting?"
                     : "Start a Quern meeting and capture it now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Not now") { MeetingDetector.shared.dismissCurrentPrompt() }
                .buttonStyle(.bordered)
            Button("Take notes") {
                NotificationCenter.default.post(name: .recordDetectedMeetingRequested, object: detection.appName)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.purple.opacity(0.08))
        .overlay(alignment: .bottom) { Divider() }
    }

    // MARK: - Shared chrome

    func startSelectionChat(text: String, title: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else {
            statusMessage = "Select some text first"
            return
        }
        let id = "\(selectedMeeting?.id ?? "note")-\(abs(t.hashValue))"
        selectionChat = (id: id, title: title, text: t)
        selectedTab = "chat"
        statusMessage = "Chat scoped to selection"
    }

    /// Prominent Enhance control that stays readable in light and dark mode.
    /// System `.borderedProminent` + blue tint often yields an empty blue pill in dark appearance.
    @ViewBuilder
    func enhanceToolbarButton(title: String, disabled: Bool, help: String) -> some View {
        Button {
            runEnhance()
        } label: {
            HStack(spacing: 6) {
                if isEnhancing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 12, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(disabled ? Color.secondary : Color.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                disabled ? Color.primary.opacity(0.08) : Color.accentColor,
                in: RoundedRectangle(cornerRadius: 7)
            )
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(1)
        .disabled(disabled)
        .help(help)
    }

    /// Play AI summary aloud (macOS system voice).
    @ViewBuilder
    func summarySpeechBar(text: String) -> some View {
        SummarySpeechBar(text: text)
    }

    func aiEmptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.title3.weight(.medium))
                .foregroundStyle(.secondary)
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .automatic) {
            Button {
                openCreateSheet(kind: .note)
            } label: {
                Label("New note", systemImage: "square.and.pencil")
            }
            .help("New note")
        }
    }

    @ToolbarContentBuilder
    var detailToolbar: some ToolbarContent {
        // Export & Record / Note actions
        ToolbarItemGroup(placement: .primaryAction) {
            if let m = selectedMeeting {
                Menu {
                    Button {
                        attachFilesToCurrentNote()
                    } label: {
                        Label("Attach File…", systemImage: "doc.badge.plus")
                    }
                    .disabled(isAttachingFiles)
                    Button {
                        openImportSheet(appendToCurrent: true)
                    } label: {
                        Label("Add URL…", systemImage: "link.badge.plus")
                    }
                    .disabled(isImportingUrl)
                    if (m.groupName?.isEmpty ?? true), !m.transcript.isEmpty {
                        Button("Suggest folder", systemImage: "folder.badge.questionmark") { generateGroupSuggestion(for: m) }
                            .disabled(isSuggestingGroup)
                    }
                    Divider()
                    Button {
                        openExportSheet(meeting: m)
                    } label: {
                        Label("Export Markdown…", systemImage: "square.and.arrow.up")
                    }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    Button {
                        sendToObsidian(meeting: m)
                    } label: {
                        Label("Send to Obsidian", systemImage: "book.closed")
                    }
                    .disabled(!IntegrationsConfigManager.shared.config.obsidian.isConfigured)
                    Button {
                        sendToNotion(meeting: m)
                    } label: {
                        Label("Send to Notion", systemImage: "square.inset.filled")
                    }
                    .disabled(!IntegrationsConfigManager.shared.config.notion.isConfigured)
                    .help(IntegrationsConfigManager.shared.config.notion.isConfigured
                          ? "Append this item to your Notion page"
                          : "Connect Notion in Settings → Integrations")
                    if let folder = m.groupName, !folder.isEmpty {
                        Divider()
                        Button {
                            openFolderSummarize(name: folder)
                        } label: {
                            Label("Summarize Folder “\(folder)”…", systemImage: "sparkles")
                        }
                        Button {
                            openExportSheet(folder: folder)
                        } label: {
                            Label("Export Folder “\(folder)”…", systemImage: "folder")
                        }
                        Button {
                            sendFolderToObsidian(folder)
                        } label: {
                            Label("Send Folder to Obsidian…", systemImage: "book.closed")
                        }
                        .disabled(!IntegrationsConfigManager.shared.config.obsidian.isConfigured)
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                .help("Attachments, exports, and item actions")
            }

            if selectedMeeting != nil {
                Menu {
                    Button("Retry transcription from saved audio", action: retryTranscription)
                        .disabled(isRecording || isStartingRecording || isTranscribing)
                    Button("Show saved recordings") {
                        guard let id = selectedMeeting?.id else { return }
                        NSWorkspace.shared.open(recorder.getMeetingFolder(meetingId: id))
                    }
                } label: {
                    Label("Audio", systemImage: "waveform")
                }
            }

            if selectedMeeting?.isNoteType == true {
                // Notes: recording is optional / secondary
                Button {
                    toggleRecording()
                } label: {
                    Label(isRecording ? "Stop" : "Record audio", systemImage: isRecording ? "stop.circle.fill" : "mic")
                }
                .disabled(isStartingRecording || isTranscribing)
                .help(isRecording ? "Stop and attach transcript" : "Optional: record audio into this note")
            } else {
                Button {
                    toggleRecording()
                } label: {
                    Label(
                        isRecording ? "Stop Recording" : "Record",
                        systemImage: isRecording ? "stop.circle.fill" : "record.circle"
                    )
                    .symbolRenderingMode(.multicolor)
                    .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderedProminent)
                .tint(isRecording ? .red : .accentColor)
                .disabled(isStartingRecording || isTranscribing)
                .help(isRecording ? "Stop and transcribe" : "Start recording")
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
    }

    // MARK: - Create Sheet helpers

    /// Default create folder: Unfiled (don't inherit sidebar focus — that mis-filed YT into Cooking).
    func preferredCreateFolder() -> String {
        focusedFolder ?? ""
    }

    /// Open create sheet; kind is owned entirely by the sheet view.
    func openCreateSheet(kind: CreateKind) {
        if kind == .meeting, recordingSession.isBusy {
            showRecordingSession()
            return
        }
        createSheetRequest = CreateSheetRequest(kind: kind)
    }
}
