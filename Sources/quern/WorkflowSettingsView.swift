import SwiftUI
import AppKit

struct WorkflowSettingsView: View {
    @ObservedObject private var meetingPrompt = MeetingPromptController.shared
    @StateObject private var launchAtLogin = LaunchAtLogin()
    @AppStorage("autoEnhance") private var autoEnhance = true
    @AppStorage("autoExtractTasks") private var autoExtractTasks = true
    @AppStorage("translateSpeechForEnhance") private var translateSpeechForEnhance = false
    @AppStorage("liveTranscriptionEnabled") private var liveTranscriptionEnabled = true
    @AppStorage("finalTranscriptEngine") private var finalTranscriptEngine = "whisper"
    @State private var preparingSpeechModels = false
    @State private var speechModelsDownloaded = false
    @State private var speechModelStatus = ""
    @AppStorage("meetingDetectEnabled") private var meetingDetectEnabled = true
    @AppStorage("meetingDetectMode") private var meetingDetectMode = "prompt"
    @AppStorage("meetingDetectZoom") private var meetingDetectZoom = true
    @AppStorage("meetingDetectTeams") private var meetingDetectTeams = true
    @AppStorage("meetingDetectMeet") private var meetingDetectMeet = true
    @AppStorage("meetingDetectWebex") private var meetingDetectWebex = true
    @AppStorage("autoStopAfterMeetingEnd") private var askToStopAfterMeetingEnd = true
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {

                VStack(alignment: .leading, spacing: 12) {
                    Text("Startup")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Toggle("Open Quern at login", isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.setEnabled($0) }
                    ))
                    .help("Start Quern automatically when you sign in to this Mac.")
                    if !launchAtLogin.message.isEmpty {
                        HStack {
                            Text(launchAtLogin.message).font(.caption).foregroundStyle(.secondary)
                            if launchAtLogin.needsApproval {
                                Button("Open Login Items") { launchAtLogin.openLoginItemsSettings() }
                            }
                        }
                    }
                }

                // Section 1: Workflow
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Final transcript", selection: $finalTranscriptEngine) {
                        Text("Whisper · multilingual").tag("whisper")
                        Text("FluidAudio · speaker labels (preview)").tag("fluidAudio")
                    }
                    .help("Choose the engine for the final transcript after you stop recording. Live captions continue to use Whisper.")
                    if finalTranscriptEngine == "fluidAudio" {
                        Text("Adds anonymous speaker labels. Parakeet v3 supports 25 European languages, not Tamil; live captions use Whisper.")
                            .font(.caption).foregroundStyle(.secondary)
                        if speechModelsDownloaded {
                            Label("Models downloaded", systemImage: "checkmark.circle.fill")
                                .font(.caption).foregroundStyle(.green)
                        } else {
                            Button(preparingSpeechModels ? "Preparing models…" : "Download models") {
                                preparingSpeechModels = true
                                speechModelStatus = ""
                                Task {
                                    defer { preparingSpeechModels = false }
                                    do {
                                        try await NativeSpeechBackend.shared.prepare()
                                        speechModelsDownloaded = await NativeSpeechBackend.shared.modelsDownloaded()
                                    } catch { speechModelStatus = error.localizedDescription }
                                }
                            }.disabled(preparingSpeechModels)
                        }
                        if !speechModelStatus.isEmpty { Text(speechModelStatus).font(.caption).textSelection(.enabled) }
                    } else {
                        Text("Uses multilingual Whisper with automatic language detection for mixed-language meetings; speaker labels are unavailable.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .task(id: finalTranscriptEngine) {
                    speechModelsDownloaded = await NativeSpeechBackend.shared.modelsDownloaded()
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("After recording")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)

                    settingsToggleRow(
                        title: "Translate speech to English for Enhance",
                        subtitle: "Whisper translates saved audio for summaries. Original transcript stays unchanged; adds a processing pass.",
                        isOn: $translateSpeechForEnhance
                    )

                    settingsToggleRow(
                        title: "Summarize meetings automatically",
                        subtitle: "Generate AI summaries automatically when recording stops",
                        isOn: $autoEnhance
                    )

                    settingsToggleRow(
                        title: "Auto-extract tasks",
                        subtitle: "After Enhance, pull action items into the Tasks list",
                        isOn: $autoExtractTasks
                    )

                    settingsToggleRow(
                        title: "Live transcription",
                        subtitle: "While recording, show a rolling transcript (uses local Whisper). A final pass still runs when you stop.",
                        isOn: $liveTranscriptionEnabled
                    )
                }

                // Meeting detection
                VStack(alignment: .leading, spacing: 12) {
                    Text("Meeting detection")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)

                    settingsToggleRow(
                        title: "Detect meetings",
                        subtitle: "Watch for Zoom, Teams, Google Meet, or Webex and offer to record in Quern.",
                        isOn: $meetingDetectEnabled
                    )
                    .onChange(of: meetingDetectEnabled) { _, on in
                        MeetingDetector.shared.start()
                        if !on { RecordingStatus.shared.clearDetectedMeeting() }
                    }

                    settingsToggleRow(
                        title: "Ask to stop after 3 minutes of inactivity",
                        subtitle: "After 3 minutes without meeting microphone activity, ask whether to stop. Ignoring the prompt keeps recording.",
                        isOn: $askToStopAfterMeetingEnd
                    )
                    .onChange(of: askToStopAfterMeetingEnd) { _, _ in MeetingDetector.shared.start() }

                    if meetingDetectEnabled {
                        Picker("When detected", selection: $meetingDetectMode) {
                            Text("Ask first (recommended)").tag("prompt")
                            Text("Auto-start recording").tag("auto")
                        }
                        .help("Choose whether Quern asks before recording a detected meeting or starts recording automatically.")

                        Toggle("Zoom", isOn: $meetingDetectZoom).help("Detect meetings in the Zoom app.")
                        Toggle("Microsoft Teams", isOn: $meetingDetectTeams).help("Detect meetings in Microsoft Teams.")
                        Toggle("Google Meet (browser)", isOn: $meetingDetectMeet).help("Detect Google Meet sessions in a supported browser.")
                        Toggle("Webex", isOn: $meetingDetectWebex).help("Detect meetings in Webex.")
                        Text(meetingPrompt.notificationStatus)
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("Test meeting prompt") { meetingPrompt.testPrompt() }
                            Button("Notification settings") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            Button("Screen recording settings") { PermissionHelper.openScreenRecordingSettings() }
                        }
                        .onAppear { meetingPrompt.refreshAuthorization() }
                    }
                }

            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if !PreviewLibrary.isEnabled { launchAtLogin.refresh() } }
    }

    @ViewBuilder
    private func settingsToggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .help(subtitle)
            .padding(.vertical, 6)
    }

}
