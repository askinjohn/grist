import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AVFoundation

extension MainView {
    // MARK: Meeting-focused UI

    @ViewBuilder
    var meetingDetailView: some View {
        if let meeting = selectedMeeting {
            contextualChatLayout(for: meeting, content: meetingDetailContent)
        } else {
            meetingDetailContent
        }
    }

    @ViewBuilder
    var meetingDetailContent: some View {
        VStack(spacing: 0) {
            if let m = selectedMeeting {
                metadataBar(for: m)
            }
            Divider()

            HStack(spacing: 12) {
                Picker("", selection: $selectedTab) {
                    Text("Summary").tag("summary")
                    Text("Notes").tag("notes")
                    Text("Transcript").tag("transcript")
                    Text("Chat").tag("chat")
                }
                .pickerStyle(.segmented)
                .frame(width: 320)

                HowItWorksHelp(title: selectedTab.capitalized, points: QuernHelpContent.page(selectedTab.capitalized))

                Spacer()

                Button { showsContextualChat.toggle() } label: {
                    Image(systemName: showsContextualChat ? "sidebar.right" : "sparkles")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Ask this meeting")
                .accessibilityLabel(showsContextualChat ? "Close meeting chat" : "Ask this meeting")

                if selectedTab == "summary", !isRecording { aiConfigControls }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            if let suggestion = suggestedGroup, (selectedMeeting?.groupName?.isEmpty ?? true) {
                HStack {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.purple)
                    Text("Suggested Folder: **\(suggestion)**")
                    Spacer()
                    Button("Accept") {
                        if var m = selectedMeeting {
                            m.groupName = suggestion
                            db.saveFolder(suggestion)
                            db.saveMeeting(m)
                            loadMeetings()
                            suggestedGroup = nil
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                    .controlSize(.small)
                }
                .padding()
                .background(Color.purple.opacity(0.1))
            }

            if selectedTab == "transcript", selectedMeeting?.id == recordingMeetingId, isRecording {
                recordingWorkspace
            } else {
                aiContentView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    var manualNotesView: some View {
        // Meeting detail “Notes” tab — write freely; Add URL appends articles/YouTube into this same item
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Notes")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !noteSelectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        startSelectionChat(text: noteSelectedText, title: selectedMeeting?.title ?? "Meeting")
                    } label: {
                        Label("Chat selection", systemImage: "text.quote")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)
                    .controlSize(.small)
                }
                Button {
                    openImportSheet(appendToCurrent: true)
                } label: {
                    Label("Add URL", systemImage: "link.badge.plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Import an article or YouTube captions into this meeting")
                .disabled(isImportingUrl || selectedMeeting == nil)
                Button {
                    attachFilesToCurrentNote()
                } label: {
                    Label(isAttachingFiles ? "Attaching…" : "Attach file", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Append .md, .txt, or .pdf text into these notes for AI")
                .disabled(isAttachingFiles || selectedMeeting == nil)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)

            MarkdownNoteEditor(
                text: Binding(
                    get: { selectedMeeting?.manualNotes ?? "" },
                    set: { selectedMeeting?.manualNotes = $0; saveMeeting() }
                ),
                pendingFormat: $noteFormatCommand,
                selectedText: $noteSelectedText,
                fontSize: 15
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(NSColor.textBackgroundColor))
    }

    func metadataBar(for meeting: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Untitled meeting", text: Binding(
                get: { selectedMeeting?.title ?? "" },
                set: { selectedMeeting?.title = $0; saveMeeting() }
            ))
            .font(.system(size: 26, weight: .semibold)).textFieldStyle(.plain)
            .accessibilityLabel("Meeting title")
            ItemMetadataView(meeting: meeting)
            MeetingAudioPlayer(meetingID: meeting.id)
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
    }

    /// Meeting formats persist; note formats are a per-run choice and never change the Note type marker.
    var summaryFormatSelection: Binding<String> {
        Binding(get: { selectedTemplate }, set: { format in
            selectedTemplate = format
            if selectedMeeting?.isNoteType == false {
                selectedMeeting?.template = format
                saveMeeting()
            }
        })
    }

    var aiConfigControls: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Summary format", selection: summaryFormatSelection) {
                    ForEach(templates, id: \.self) { Text($0).tag($0) }
                    ForEach(customTemplates) { Text($0.name).tag($0.name) }
                }
                Toggle("Summarize after recording", isOn: $autoEnhance)
                Divider()
                Button("Extract tasks", systemImage: "checklist") { extractTasksFromCurrent() }
                    .disabled(isExtractingTasks || !meetingHasEnhanceableContent)
                Button("Suggest a title", systemImage: "textformat") { generateAutoTitle(force: true) }
                    .disabled(!meetingHasEnhanceableContent)
                Divider()
                Button("AI settings…", systemImage: "cpu") { showingSettingsSheet = true }
            } label: { Image(systemName: "slider.horizontal.3") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Summary options").help("Summary options")
            enhanceToolbarButton(
                title: isEnhancing ? "Summarizing…" : "Summarize",
                disabled: isEnhancing || isRecording || isTranscribing || !meetingHasEnhanceableContent,
                help: "Summarize the original transcript and notes"
            )
        }
    }

    /// Meeting can enhance from transcript and/or written notes.
    var meetingHasEnhanceableContent: Bool {
        guard let m = selectedMeeting else { return false }
        let t = m.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = m.manualNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty && !t.hasPrefix("[Error") { return true }
        return !n.isEmpty
    }

    var recordingWorkspace: some View {
        LiveTranscriptView(service: liveTranscription)
    }

    @ViewBuilder
    var aiContentView: some View {
        switch selectedTab {
        case "summary":
            if let summary = selectedMeeting?.summary, !summary.isEmpty {
                VStack(spacing: 0) {
                    summarySpeechBar(text: summary)
                    MarkdownView.summary(summary)
                        .frame(maxWidth: 860, alignment: .topLeading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            } else {
                aiEmptyState(
                    icon: "wand.and.stars",
                    title: isEnhancing ? "Summarizing…" : "No summary yet",
                    subtitle: meetingHasEnhanceableContent ? "Summarize this meeting when you’re ready." : "Record a meeting or add notes."
                )
            }
        case "notes":
            manualNotesView
        case "chat":
            if let m = selectedMeeting {
                if let sel = selectionChat {
                    ChatView(
                        scope: .selection(id: sel.id, title: sel.title, text: sel.text),
                        selectedModel: selectedModel,
                        customModelName: customModelName,
                        onExitSelection: { selectionChat = nil }
                    )
                    .id("sel-\(sel.id)")
                } else {
                    ChatView(scope: .item(m), selectedModel: selectedModel, customModelName: customModelName)
                        .id(m.id)
                }
            }
        case "transcript":
            liveOrSavedTranscriptView
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    var liveOrSavedTranscriptView: some View {
        let saved = selectedMeeting?.transcript ?? ""
        let isActiveItem = selectedMeeting?.id == recordingMeetingId
        let showLive = isActiveItem && (isRecording || (isTranscribing && !recordingSession.isRetrying))

        if showLive {
            LiveTranscriptView(service: liveTranscription, isFinalizing: isTranscribing)
        } else if !saved.isEmpty {
            VStack(spacing: 0) {
                if let evidence = transcriptEvidenceQuery, !evidence.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "quote.opening")
                            .foregroundStyle(.purple)
                        Text("Task evidence: \(evidence)")
                            .font(.caption)
                            .lineLimit(2)
                        Spacer()
                        Button("Clear") { transcriptEvidenceQuery = nil }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Color.purple.opacity(0.08))
                }
                MarkdownView(markdown: saved, compact: true)
                    .frame(maxWidth: 860, alignment: .topLeading)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else {
            aiEmptyState(
                icon: "waveform",
                title: "No transcript yet",
                subtitle: "Start a recording to capture this meeting."
            )
        }
    }
}
