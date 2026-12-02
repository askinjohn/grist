import SwiftUI

extension MainView {
    var itemListColumn: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(isSearching ? "Search" : libraryBrowserTitle)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Menu {
                    Picker("Sort", selection: $librarySort) {
                        ForEach(LibrarySort.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .accessibilityLabel("Sort items")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search items", text: $searchText)
                    .textFieldStyle(.plain)
                    .onChange(of: searchText) { _, value in handleSearchQueryChange(value) }
                    .onSubmit {
                        if let first = filteredMeetings.first { openSearchResult(first) }
                    }
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(9)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            if libraryFilter == .tasks && !isSearching {
                ContentUnavailableView("Tasks", systemImage: "checklist")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if libraryFilter == .askEverything && !isSearching {
                ContentUnavailableView("Ask everything", systemImage: "sparkles")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredMeetings.isEmpty {
                ContentUnavailableView(isSearching ? "No results" : "No items",
                                       systemImage: isSearching ? "magnifyingglass" : "tray")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(LibraryPresentation.sections(filteredMeetings, sort: librarySort)) { section in
                        Section {
                            libraryRows(section.items)
                        } header: {
                            if !section.title.isEmpty {
                                Text(section.title)
                                    .listSectionSeparator(.hidden, edges: .all)
                                    .listRowSeparator(.hidden, edges: .all)
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .listSectionSeparator(.hidden)
                .scrollContentBackground(.hidden)
            }
        }
        .background(.background)
    }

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
                                if !section.title.isEmpty {
                                    Text(section.title)
                                        .listSectionSeparator(.hidden, edges: .all)
                                        .listRowSeparator(.hidden, edges: .all)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .listSectionSeparator(.hidden)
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
                    .padding(.horizontal, 8)
                    .background(selectedMeeting?.id == item.id ? Color.accentColor.opacity(0.10) : .clear,
                                in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .listRowSeparator(.hidden)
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
