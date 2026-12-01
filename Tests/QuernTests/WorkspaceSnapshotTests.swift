import AppKit
import SwiftUI
import Testing
@testable import quern

@MainActor
struct WorkspaceSnapshotTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["QUERN_RENDER_PREVIEWS"] == "1"))
    func renderNativeWorkspaceAtCompactAndStandardSizes() async throws {
        try #require(PreviewLibrary.isEnabled, "Snapshot rendering requires a synthetic preview directory")
        let directory = try #require(ProcessInfo.processInfo.environment["QUERN_SNAPSHOT_DIRECTORY"])
        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        _ = NSApplication.shared
        PreviewLibrary.seedIfNeeded()
        for (name, screen, width, height, dark) in [
            ("today-standard", PreviewLibrary.Screen.today, 1280.0, 800.0, false),
            ("meeting-chat-standard", .meetingChat, 1440, 900, false),
            ("today-compact-dark", .today, 1100, 700, true),
            ("library-standard", .library, 1280, 800, false),
            ("meeting-standard", .meeting, 1280, 800, false),
            ("meeting-compact-dark", .meeting, 1100, 700, true),
            ("note-compact", .note, 1100, 700, false),
            ("transcript-standard-dark", .transcript, 1280, 800, true)
        ] {
            let view = MainView(previewScreen: screen)
                .environment(\.colorScheme, dark ? .dark : .light)
            try await render(view, size: NSSize(width: width, height: height), dark: dark,
                             to: output.appendingPathComponent(name + ".png"))
        }
        let creation = CreateItemSheet(initialKind: .meeting, folders: ["Product", "Team"],
                                       presetModels: ["Local model"], templates: ["Standard Summary"],
                                       customTemplates: [], initialFolder: "", initialModel: "Local model",
                                       onCancel: {}, onCreate: { _ in })
        try await render(creation, size: NSSize(width: 520, height: 460), dark: false,
                         to: output.appendingPathComponent("create-meeting.png"))
    }

    private func render<Content: View>(_ content: Content, size: NSSize, dark: Bool, to url: URL) async throws {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        NSApplication.shared.appearance = appearance
        let background = dark ? Color(nsColor: NSColor(calibratedWhite: 0.12, alpha: 1)) : Color.white
        let host = NSHostingView(rootView: content
            .environment(\.colorScheme, dark ? .dark : .light)
            .preferredColorScheme(dark ? .dark : .light)
            .frame(width: size.width, height: size.height)
            .background(background))
        host.appearance = appearance
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        // Give SwiftUI's native controls and locally rendered Markdown a layout turn.
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        appearance.performAsCurrentDrawingAppearance {
            host.cacheDisplay(in: host.bounds, to: bitmap)
        }
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: url)
        #expect(png.count > 10_000)
    }
}
