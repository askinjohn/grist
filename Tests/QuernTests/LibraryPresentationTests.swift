import Foundation
import Testing
@testable import quern

struct LibraryPresentationTests {
    func item(_ id: String, title: String = "Note", at time: Double) -> Meeting {
        Meeting(id: id, title: title, timestamp: time, manualNotes: "", transcript: "", summary: "", template: "Note")
    }

    @Test func orderingIsStableAndTitleSortUsesNaturalNumbers() {
        let items = [item("b", title: "Note 10", at: 1), item("a", title: "Note 2", at: 1), item("c", title: "Note 1", at: 2)]
        #expect(LibraryPresentation.sorted(items, by: .newest).map(\.id) == ["c", "a", "b"])
        #expect(LibraryPresentation.sorted(items, by: .oldest).map(\.id) == ["a", "b", "c"])
        #expect(LibraryPresentation.sorted(items, by: .title).map(\.id) == ["c", "a", "b"])
    }

    @Test func groupingUsesLocalCalendarDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 19_800)!
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let items = [item("today", at: today.addingTimeInterval(1).timeIntervalSince1970),
                     item("yesterday", at: yesterday.addingTimeInterval(1).timeIntervalSince1970)]
        let groups = LibraryPresentation.sections(items, sort: .newest, calendar: calendar, now: now)
        #expect(groups.map(\.title) == ["Today", "Yesterday"])
        #expect(groups.map { $0.items.map(\.id) } == [["today"], ["yesterday"]])
        #expect(LibraryPresentation.sections([], sort: .title).isEmpty)
    }
}
