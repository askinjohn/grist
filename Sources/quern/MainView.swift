import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AVFoundation

struct MainView: View {
    @Environment(\.openSettings) var openSettings

    // Data
    @State var meetings: [Meeting] = []
    @State var folders: [String] = []
    @State var tasks: [QuernTask] = []
    @State var selectedMeeting: Meeting? = nil
    @State var selectedTask: QuernTask? = nil
    /// Short verbatim source selected from a task. Shown when the task opens its meeting.
    @State var transcriptEvidenceQuery: String? = nil
    @State var searchText = ""
    @State var showingNewTaskSheet = false
    @State var newTaskTitle = ""
    @State var newTaskNotes = ""
    /// When creating a task while a note/meeting is open, optionally attach it as source.
    @State var newTaskLinkToOpenItem = true
    @FocusState var newTaskTitleFocused: Bool
    @State var isExtractingTasks = false
    @State var isExportingTasks = false
    /// open | done | all
    @State var taskListFilter: String = "open"
    @State var taskSort = "due"
    @State var librarySort: LibrarySort = .newest
    @AppStorage("autoExtractTasks") var autoExtractTasks = true
    @AppStorage("healthBannerDismissedAt") var healthBannerDismissedAt: Double = 0
    @State var healthReport: QuernHealthReport? = nil
    @State var showingHealthSheet = false
    @State var isCheckingHealth = false
    /// When set, open the best tab for a search hit (summary / notes / transcript).
    @State var pendingSearchReveal = false
    @State var showingNewFolderAlert = false
    @State var newFolderName = ""
    @State var showingImportUrlAlert = false
    @State var importUrlString = ""
    @State var isImportingUrl = false
    /// When true (and an item is selected), fetch content into the current note/meeting instead of creating new ones.
    @State var importAppendToSelected = false
    @State var showingImportErrorAlert = false
    @State var importErrorMessage = ""
    /// Local .md / .txt / .pdf attach into the open note body.
    @State var isAttachingFiles = false
    /// When set, Import Failed alert offers “Open in Browser”.
    @State var importErrorOpenURL: String? = nil
    /// After a web article import: offer to pull linked YouTube captions.
    @State var showingYouTubeSuggestAlert = false
    @State var suggestedYouTubeURL: String = ""
    @State var suggestedYouTubeMeetingId: String? = nil
    /// Queue when multi-import finds several pages with YouTube links.
    @State var pendingYouTubeSuggestions: [(meetingId: String, ytURL: String)] = []
    @State var isImportingSuggestedYouTube = false
    @State var showingSettingsSheet = false
    /// Folder-level multi-item summarize
    @State var showingFolderSummarizeSheet = false
    @State var folderSummarizeName: String = ""
    @State var folderSummarizePreset: FolderSummarizePreset = .actionItems
    @State var folderSummarizeCustomSpecs: String = ""
    @State var isFolderSummarizing = false
    /// Export section picker
    @State var showingExportOptionsSheet = false
    @State var exportTargetMeeting: Meeting? = nil
    @State var exportTargetFolder: String? = nil
    @State var exportOptions: ExportOptions = .default

    // AI Config — selectedModel stays in sync with ai-config.json for the active role.
    @State var selectedModel = AIConfigManager.shared.modelName(for: .enhance)
    @State var customModelName = ""
    /// Which ai-config role the model dropdown currently edits (chat / askEverything / enhance).
    @State var modelPickerRole: AIRole = .enhance
    /// True while we push config → dropdown so we don't write that change back to disk.
    @State var isApplyingModelFromConfig = false
    @State var selectedTemplate = "Standard Summary"
    @State var customTemplates: [AITemplate] = []
    @AppStorage("autoEnhance") var autoEnhance = true

    // App-owned recording lifecycle survives navigation and view recreation.
    @ObservedObject var recordingSession = RecordingSession.shared
    var isRecording: Bool { recordingSession.isRecording }
    var isStartingRecording: Bool { recordingSession.isPreparing }
    var isTranscribing: Bool { recordingSession.isTranscribing }
    var recordingMeetingId: String? { recordingSession.meetingID }
    var recordingSeconds: Int { recordingSession.elapsedSeconds }
    @State var statusMessage = ""
    @State var isEnhancing = false
    @ObservedObject var meetingDetector = MeetingDetector.shared

    // UI
    @State var selectedTab = "summary"
    @State var showsContextualChat = false
    @State var columnVisibility = NavigationSplitViewVisibility.all
    @State var suggestedGroup: String? = nil
    @State var isSuggestingGroup = false
    @State var libraryFilter: LibraryFilter = .today
    /// When set, sidebar shows only this folder (overrides library filter).
    @State var focusedFolder: String? = nil
    /// Accordion: which folders are expanded to list their files.
    @State var expandedFolders: Set<String> = []
    /// Folder currently highlighted as a drop target (drag-and-drop).
    @State var folderDropTarget: String? = nil

    // Create sheet form — present via item so kind is never stale
    @State var createSheetRequest: CreateSheetRequest? = nil
    @State var newModel = AIConfigManager.shared.modelName(for: .enhance)
    @State var autoStartRecording = true

    // Import sheet folder (mirrors create chips)
    @State var importFolderSelection: String = ""
    @State var importIsCreatingFolder = false
    @State var importNewFolderName = ""
    /// Markdown format command for the note body editor.
    @State var noteFormatCommand: MarkdownFormatCommand? = nil
    /// Live text selection from the note editor (for Chat with selection).
    @State var noteSelectedText: String = ""
    /// When set, Chat tab uses only this selected text.
    @State var selectionChat: (id: String, title: String, text: String)? = nil
    @State var noteShowPreview = false

    // Auto-organize
    @State var isOrganizing = false
    @State var showingOrganizeReport = false
    @State var organizeReportLines: [String] = []
    @State var organizeReportTitle = "Auto-organize"

    // Delete folder
    @State var folderPendingDelete: String? = nil
    @State var showingDeleteFolderConfirm = false
    // Rename folder
    @State var folderPendingRename: String? = nil
    @State var renameFolderDraft = ""
    @State var showingRenameFolderAlert = false

    /// True while reloading notes/tasks after the app becomes active (e.g. MCP wrote to the DB).
    @State var isRefreshingLibrary = false
    /// Skip the launch-time `didBecomeActive` so we don't flash the banner on cold start.
    @State var allowFocusLibraryRefresh = false

    let db = Database.shared
    let recorder = AudioRecorder.shared
    @ObservedObject var liveTranscription = LiveTranscriptionService.shared
    let ollama = OllamaClient.shared

    let templates = ["Standard Summary", "Daily Standup", "Sales Call", "Action Items Focus"]
    @State var presetModels: [String] = []

    var hasRunningBackgroundWork: Bool {
        isEnhancing || isImportingUrl || isAttachingFiles || isOrganizing
            || isExtractingTasks || isExportingTasks || isFolderSummarizing || isImportingSuggestedYouTube
    }

    init(previewScreen: PreviewLibrary.Screen? = nil) {
        guard PreviewLibrary.isEnabled, let screen = previewScreen else { return }
        let database = Database.shared
        _meetings = State(initialValue: database.fetchActiveMeetings())
        _folders = State(initialValue: database.fetchFolders())
        _tasks = State(initialValue: database.fetchTasks(includeDone: true))
        _libraryFilter = State(initialValue: screen == .today ? .today : .all)
        if screen == .meeting || screen == .meetingChat || screen == .transcript {
            _selectedMeeting = State(initialValue: database.getMeeting(id: "preview-planning"))
            _selectedTab = State(initialValue: screen == .transcript ? "transcript" : "summary")
            _showsContextualChat = State(initialValue: screen == .meetingChat)
        } else if screen == .note {
            _selectedMeeting = State(initialValue: database.getMeeting(id: "preview-note"))
            _selectedTab = State(initialValue: "notes")
            _noteShowPreview = State(initialValue: true)
        }
    }

    // MARK: - Body

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } content: {
            itemListColumn
                .navigationSplitViewColumnWidth(min: 230, ideal: 285, max: 360)
        } detail: {
            if selectedMeeting != nil {
                detailContent
            } else if isSearching {
                ContentUnavailableView("Select an item", systemImage: "text.page")
            } else if libraryFilter == .today && focusedFolder == nil {
                todayDetailView
            } else if libraryFilter == .tasks && focusedFolder == nil {
                tasksDetailView
            } else if libraryFilter == .askEverything && focusedFolder == nil {
                globalChatDetail
            } else {
                ContentUnavailableView("Select an item", systemImage: "text.page")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            RecordingSessionBanner(session: recordingSession, openRecording: showRecordingSession)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !statusMessage.isEmpty, !recordingSession.isBusy {
                HStack(spacing: 10) {
                    if hasRunningBackgroundWork { ProgressView().controlSize(.mini) }
                    Text(statusMessage).font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Dismiss", systemImage: "xmark") { statusMessage = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                }
                .padding(.horizontal, 20).padding(.vertical, 9).background(.background)
            }
        }
        .task(id: statusMessage) {
            guard !statusMessage.isEmpty else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            if !hasRunningBackgroundWork { statusMessage = "" }
        }
        .frame(minWidth: showsContextualChat ? 1240 : 1000, minHeight: 620)
        .navigationTitle("")
        .toolbar { toolbarContent }
        .sheet(item: $createSheetRequest) { request in
            CreateItemSheet(
                initialKind: request.kind,
                folders: folders,
                presetModels: presetModels,
                templates: templates,
                customTemplates: customTemplates,
                initialFolder: preferredCreateFolder(),
                initialModel: newModel,
                onCancel: { createSheetRequest = nil },
                onCreate: { payload in
                    createSheetRequest = nil
                    createSession(from: payload)
                }
            )
            .id(request.id) // force fresh state per open (Meeting vs Note)
        }
        .sheet(isPresented: $showingSettingsSheet) {
            // Fixed chrome size; each tab scrolls inside (see SettingsView).
            SettingsView()
                .frame(width: SettingsView.sheetWidth, height: SettingsView.sheetHeight)
                .overlay(alignment: .topTrailing) {
                    Button {
                        showingSettingsSheet = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .padding(16)
                    .help("Close")
                }
        }
        .onAppear {
            QuernLog.log("[Quern] app MainView.onAppear logFile=\(QuernLog.path)")
            loadMeetings()
            loadTemplates()
            guard !PreviewLibrary.isEnabled else { return }
            // Config → dropdown immediately (don't wait for Ollama)
            ensureConfigModelsInPicker()
            syncModelPickerFromConfig(for: currentModelPickerRole())
            Task {
                do {
                    let models = try await ollama.getModels()
                    await MainActor.run {
                        applyOllamaModelsToPicker(models)
                        syncModelPickerFromConfig(for: currentModelPickerRole())
                    }
                } catch {
                    await MainActor.run {
                        // Keep any config model names already in the list so selection still shows.
                        if presetModels.isEmpty {
                            presetModels = ["Ollama not running"]
                            ensureConfigModelsInPicker()
                        }
                        syncModelPickerFromConfig(for: currentModelPickerRole())
                    }
                }
            }
            refreshHealthCheck(showSheetIfNeeded: true)
            // Launch also posts didBecomeActive — wait a beat before treating focus as a refresh.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                allowFocusLibraryRefresh = true
            }
        }
        .overlay(alignment: .top) {
            if isRefreshingLibrary {
                libraryRefreshBanner
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(20)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isRefreshingLibrary)
        .sheet(isPresented: $showingHealthSheet) {
            healthChecklistSheet
        }
        .onChange(of: libraryFilter) { _, _ in
            syncModelPickerFromConfig(for: currentModelPickerRole())
        }
        .onChange(of: selectedTab) { _, _ in
            syncModelPickerFromConfig(for: currentModelPickerRole())
        }
        .onChange(of: selectedModel) { _, newVal in
            guard !isApplyingModelFromConfig else { return }
            persistModelPickerToConfig(model: newVal)
        }
        .onChange(of: customModelName) { _, newVal in
            guard !isApplyingModelFromConfig else { return }
            if selectedModel == "custom", !newVal.isEmpty {
                persistModelPickerToConfig(model: newVal)
            }
        }
        .onChange(of: showingSettingsSheet) { _, open in
            // After Settings → AI Models edits, reload dropdown from file
            if !open {
                AIConfigManager.shared.reloadFromDisk()
                ensureConfigModelsInPicker()
                syncModelPickerFromConfig(for: currentModelPickerRole())
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard allowFocusLibraryRefresh else { return }
            refreshLibraryOnFocus()
        }
        .onOpenURL(perform: handleWidgetURL)
        .onReceive(NotificationCenter.default.publisher(for: .meetingDeleted)) { note in
            let deletedId = note.object as? String
            let wasSelectedId = selectedMeeting?.id
            // Soft-delete one meeting/note only — never remove the parent folder.
            loadMeetings()
            if let deletedId, wasSelectedId == deletedId {
                selectedMeeting = meetings.first
            } else if let wasSelectedId, meetings.first(where: { $0.id == wasSelectedId }) == nil {
                selectedMeeting = meetings.first
            }
            if deletedId != nil {
                statusMessage = "Item deleted"
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .exportMeetingRequested)) { note in
            guard let id = note.object as? String,
                  let m = meetings.first(where: { $0.id == id }) ?? db.getMeeting(id: id) else { return }
            openExportSheet(meeting: m)
        }
        .onReceive(NotificationCenter.default.publisher(for: .newMeetingRequested)) { note in
            let kind: CreateKind
            if let raw = note.object as? String, let k = CreateKind(rawValue: raw) {
                kind = k
            } else {
                kind = .meeting
            }
            openCreateSheet(kind: kind)
        }
        .onChange(of: recordingSession.completion?.id) { _, _ in
            if let result = recordingSession.completion { applyRecordingCompletion(result) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showQuernWindowRequested)) { _ in
            NSApp.activate(ignoringOtherApps: true)
            for window in NSApp.windows where window.isVisible || window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: .recordDetectedMeetingRequested)) { note in
            let trimmed = (note.object as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (trimmed?.isEmpty == false) ? trimmed : nil
            startMeetingFromDetection(appName: name)
        }
        .onChange(of: selectedMeeting?.id) { _, id in
            suggestedGroup = nil
            if let id {
                loadDetails(id: id)
                if let m = selectedMeeting {
                    if pendingSearchReveal || isSearching {
                        pendingSearchReveal = false
                        revealSearchMatch(in: m)
                    } else if id == recordingSession.meetingID {
                        selectedTab = "transcript"
                    } else if m.isNoteType {
                        // Notes open on Write; long imports default to Preview (reading mode)
                        selectedTab = "notes"
                        let longBody = m.manualNotes.count > 400 || m.transcript.count > 400
                        noteShowPreview = longBody
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .libraryContentChanged)) { _ in loadMeetings() }
        .onReceive(NotificationCenter.default.publisher(for: .revealAskEvidence)) { notification in
            guard let evidence = notification.object as? AskEvidence,
                  let id = evidence.meetingID,
                  let meeting = db.getMeeting(id: id), !meeting.isDeleted else { return }
            searchText = ""
            focusedFolder = nil
            libraryFilter = .all
            selectedMeeting = meeting
            selectedTask = nil
            transcriptEvidenceQuery = evidence.quote
            DispatchQueue.main.async { selectedTab = evidence.section == "title" ? "notes" : evidence.section }
        }
        .onChange(of: taskListFilter) { _, _ in selectedTask = nil }
        .onChange(of: searchText) { _, query in
            handleSearchQueryChange(query)
        }

    }
}
