import Foundation

enum LibrarySort: String, CaseIterable {
    case newest, oldest, title
    var label: String {
        switch self { case .newest: "Newest"; case .oldest: "Oldest"; case .title: "Title" }
    }
}

/// Pure ordering and grouping; the library view only renders sections and user actions.
enum LibraryPresentation {
    struct Section: Identifiable {
        let id: String
        let title: String
        var items: [Meeting]
    }

    static func sorted(_ items: [Meeting], by sort: LibrarySort) -> [Meeting] {
        items.sorted {
            if sort == .title {
                let result = $0.title.localizedStandardCompare($1.title)
                if result != .orderedSame { return result == .orderedAscending }
            } else if $0.timestamp != $1.timestamp {
                return sort == .newest ? $0.timestamp > $1.timestamp : $0.timestamp < $1.timestamp
            }
            return $0.id < $1.id
        }
    }

    static func sections(_ items: [Meeting], sort: LibrarySort, calendar: Calendar = .current,
                         now: Date = .now) -> [Section] {
        let ordered = sorted(items, by: sort)
        guard sort != .title else { return ordered.isEmpty ? [] : [Section(id: "all", title: "", items: ordered)] }
        var result: [Section] = []
        for item in ordered {
            let date = Date(timeIntervalSince1970: item.timestamp)
            let day = calendar.startOfDay(for: date)
            let key = String(day.timeIntervalSince1970)
            let title: String
            if calendar.isDate(date, inSameDayAs: now) { title = "Today" }
            else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { title = "Yesterday" }
            else { title = date.formatted(date: .abbreviated, time: .omitted) }
            if result.last?.id == key { result[result.count - 1].items.append(item) }
            else { result.append(Section(id: key, title: title, items: [item])) }
        }
        return result
    }
}
