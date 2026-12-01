import SwiftUI

/// Quiet, shared item context; controls belong in the workspace toolbar.
struct ItemMetadataView: View {
    let meeting: Meeting

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                Text(meeting.formattedCreated)
                if let folder = meeting.groupName, !folder.isEmpty {
                    Label(folder, systemImage: "folder")
                }
                if let duration = meeting.formattedDuration {
                    Label(duration, systemImage: "clock").monospacedDigit()
                }
                let text = meeting.isNoteType ? meeting.manualNotes : meeting.transcript
                let count = text.split(whereSeparator: \.isWhitespace).count
                if count > 0 { Text("\(count) words") }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}
