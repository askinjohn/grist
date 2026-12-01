import Foundation
import Testing
@testable import quern

struct MeetingAudioArchiveTests {
    @Test func prefersMergedAudioAndFallsBackToAvailableRecording() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let meeting = root.appendingPathComponent("meetings/meeting-1", isDirectory: true)
        try FileManager.default.createDirectory(at: meeting, withIntermediateDirectories: true)
        let system = meeting.appendingPathComponent("system.wav")
        try Data(repeating: 1, count: 128).write(to: system)
        #expect(MeetingAudioArchive.fileURL(for: "meeting-1", supportDirectory: root) == system)

        let merged = meeting.appendingPathComponent("mono.wav")
        try Data(repeating: 2, count: 128).write(to: merged)
        #expect(MeetingAudioArchive.fileURL(for: "meeting-1", supportDirectory: root) == merged)
    }

    @Test func rejectsPathTraversalAndMissingArchives() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(MeetingAudioArchive.fileURL(for: "../outside", supportDirectory: root) == nil)
        #expect(MeetingAudioArchive.fileURL(for: "meeting-1", supportDirectory: root) == nil)
    }
}
