import SwiftUI

extension MainView {
    var libraryBrowserTitle: String {
        if isSearching { return "Search results" }
        if let focusedFolder { return focusedFolder }
        switch libraryFilter {
        case .all: return "All items"
        case .unfiled: return "Unfiled"
        case .meetings: return "Meetings"
        case .notes: return "Notes"
        default: return "Library"
        }
    }

    var libraryBrowserView: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(libraryBrowserTitle).font(.title2.weight(.semibold))
                Text(filteredMeetings.count, format: .number).font(.callout).foregroundStyle(.tertiary)
                Spacer()
                Picker("Sort", selection: $librarySort) {
                    ForEach(LibrarySort.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden().frame(width: 120)
                .accessibilityLabel("Sort library")
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            Divider()
            if filteredMeetings.isEmpty {
                ContentUnavailableView {
                    Label(isSearching ? "No results" : "No items yet", systemImage: isSearching ? "magnifyingglass" : "tray")
                } description: {
                    if isSearching { Text("Try another word or phrase.") }
                } actions: {
                    if !isSearching {
                        Button("New note") { openCreateSheet(kind: .note) }.buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    if isSearching {
                        let notes = browserItems.filter(\.isNoteType)
                        let meetings = browserItems.filter { !$0.isNoteType }
                        if !notes.isEmpty { Section("Notes") { libraryRows(notes) } }
                        if !meetings.isEmpty { Section("Meetings") { libraryRows(meetings) } }
                    } else {
                        ForEach(LibraryPresentation.sections(filteredMeetings, sort: librarySort)) { section in
                            Section {
                                libraryRows(section.items)
                            } header: {
                                if !section.title.isEmpty { Text(section.title) }
                            }
                        }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }

    var browserItems: [Meeting] { LibraryPresentation.sorted(filteredMeetings, by: librarySort) }

    @ViewBuilder
    func libraryRows(_ items: [Meeting]) -> some View {
        ForEach(items) { item in
            Button {
                if isSearching { openSearchResult(item) } else { selectedMeeting = item }
                selectedTask = nil
            } label: {
                LibraryItemRow(item: item, searchText: searchText)
            }
            .buttonStyle(.plain)
            .draggable(item.id)
            .contextMenu {
                Menu("Move to folder") {
                    Button("Unfiled") { _ = acceptDrop([item.id], toFolder: nil) }
                    ForEach(folders, id: \.self) { folder in Button(folder) { _ = acceptDrop([item.id], toFolder: folder) } }
                }
                Button("Export…") { openExportSheet(meeting: item) }
                Button("Delete", role: .destructive) { db.softDeleteMeeting(id: item.id); loadMeetings() }
            }
        }
    }
}
