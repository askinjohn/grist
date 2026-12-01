import SwiftUI

struct LibraryItemRow: View {
    let item: Meeting
    var searchText = ""

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.isNoteType ? "note.text" : "waveform")
                .foregroundStyle(.secondary).frame(width: 24).padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                Text(SearchEvidence.highlight(item.title.isEmpty ? "Untitled" : item.title, query: searchText))
                    .font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                if !searchText.isEmpty, let hit = SearchEvidence.match(item, query: searchText) {
                    Text(SearchEvidence.highlight(hit.quote, query: searchText))
                        .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 6) {
                    Text(item.kindLabel)
                    if let duration = item.formattedDuration { Text("·"); Text(duration).monospacedDigit() }
                    if let folder = item.groupName, !folder.isEmpty { Text("·"); Text(folder).lineLimit(1) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text(Date(timeIntervalSince1970: item.timestamp), format: .dateTime.hour().minute())
                .font(.caption).foregroundStyle(.tertiary).padding(.top, 3)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
