import SwiftUI
import AppKit

// MARK: - App Entry Point

@main
struct QuernApp: App {
    @NSApplicationDelegateAdaptor(QuernApplicationDelegate.self) private var applicationDelegate
    // Shared singleton — use ObservedObject so Published updates refresh the menu bar label.
    @ObservedObject private var recordingStatus = RecordingStatus.shared

    init() {
        // Move ~/Library/Application Support/Grist → Quern when needed (library, whisper, configs).
        if PreviewLibrary.isEnabled { PreviewLibrary.seedIfNeeded() }
        QuernPaths.migrateLegacyIfNeeded()
        // Repair whisper-cli @rpath if it still points at the old Grist folder.
        if !PreviewLibrary.isEnabled { QuernPaths.fixWhisperRpathsIfNeeded() }
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NSApplication.shared.activate(ignoringOtherApps: true)
            if let window = NSApplication.shared.windows.first {
                window.titlebarSeparatorStyle = .none
                window.makeKeyAndOrderFront(nil)
            }
        }
        DispatchQueue.main.async {
            if !PreviewLibrary.isEnabled {
                MeetingPromptController.shared.configure()
                MeetingDetector.shared.start()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") {
                    NotificationCenter.default.post(name: .newMeetingRequested, object: CreateKind.note.rawValue)
                }
                .keyboardShortcut("n", modifiers: .command)
                Button("New Meeting") {
                    NotificationCenter.default.post(name: .newMeetingRequested, object: CreateKind.meeting.rawValue)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .frame(width: SettingsView.sheetWidth, height: SettingsView.sheetHeight)
        }

        MenuBarExtra {
            menuBarContent
        } label: {
            Label {
                Text(menuBarTitle)
            } icon: {
                Image(systemName: menuBarSymbol)
            }
            .help(menuBarHelp)
        }
    }

    private var menuBarTitle: String {
        if recordingStatus.isRecording {
            return "Quern · REC \(recordingStatus.formattedElapsed)"
        }
        if recordingStatus.hasDetectedMeeting {
            return "Quern · \(recordingStatus.detectedMeetingApp)"
        }
        return "Quern"
    }

    private var menuBarSymbol: String {
        if recordingStatus.isRecording {
            return "record.circle.fill"
        }
        if recordingStatus.hasDetectedMeeting {
            return "bell.badge.fill"
        }
        return "waveform"
    }

    private var menuBarHelp: String {
        if recordingStatus.isRecording {
            return "Recording \(recordingStatus.formattedElapsed) — click to stop or show Quern"
        }
        if recordingStatus.hasDetectedMeeting {
            return "\(recordingStatus.detectedMeetingApp) detected — record in Quern?"
        }
        return "Quern"
    }

    @ViewBuilder
    private var menuBarContent: some View {
        if recordingStatus.isRecording {
            Text("Recording \(recordingStatus.formattedElapsed)")
                .foregroundStyle(.secondary)
            Button("Stop Recording") {
                Task { await RecordingSession.shared.stop() }
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])
            Button("Show Recording Panel") {
                MeetingPromptController.shared.showLivePanel()
            }
            Button("Show Quern") {
                NSApp.activate(ignoringOtherApps: true)
                NotificationCenter.default.post(name: .showQuernWindowRequested, object: nil)
            }
        } else if recordingStatus.hasDetectedMeeting {
            Text("\(recordingStatus.detectedMeetingApp) looks active")
                .foregroundStyle(.secondary)
            if !recordingStatus.detectedMeetingDetail.isEmpty {
                Text(recordingStatus.detectedMeetingDetail)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
            Button("Record in Quern") {
                NotificationCenter.default.post(
                    name: .recordDetectedMeetingRequested,
                    object: recordingStatus.detectedMeetingApp
                )
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Not now") {
                MeetingDetector.shared.dismissCurrentPrompt()
            }
        }

        Button("New Meeting") {
            NSApp.activate(ignoringOtherApps: true)
            NotificationCenter.default.post(name: .showQuernWindowRequested, object: nil)
            NotificationCenter.default.post(name: .newMeetingRequested, object: CreateKind.meeting.rawValue)
        }
        Button("New Note") {
            NSApp.activate(ignoringOtherApps: true)
            NotificationCenter.default.post(name: .showQuernWindowRequested, object: nil)
            NotificationCenter.default.post(name: .newMeetingRequested, object: CreateKind.note.rawValue)
        }


        Button("Settings...") {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
        .keyboardShortcut(",")


        Button("Quit Quern") {
            MeetingDetector.shared.stop()
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

extension Notification.Name {
    static let newMeetingRequested = Notification.Name("newMeetingRequested")
}

/// App termination is part of the capture lifecycle, not a view callback.
@MainActor
final class QuernApplicationDelegate: NSObject, NSApplicationDelegate {
    private var awaitingTermination = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard RecordingSession.shared.isBusy else { return .terminateNow }
        if !awaitingTermination {
            awaitingTermination = true
            Task {
                await RecordingSession.shared.finishBeforeQuit()
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }
}
