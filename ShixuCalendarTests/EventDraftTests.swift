import XCTest
@testable import ShixuCalendar

@MainActor final class EventDraftTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: zone)!
        return value
    }

    func testNewDraftUsesSelectedCalendarZoneForDefaultHour() throws {
        let cal = calendar("Asia/Shanghai")
        let date = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 16)))
        let draft = EventDraft(date: date, calendar: cal)
        XCTAssertEqual(draft.timeZoneID, "Asia/Shanghai")
        XCTAssertEqual(cal.component(.hour, from: draft.start), 14)
        XCTAssertEqual(cal.component(.day, from: draft.start), 16)
    }

    func testSelectedRangeCreatesExclusiveAllDayEndAcrossDST() throws {
        let cal = calendar("America/New_York")
        let first = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 3, day: 7)))
        let last = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 3, day: 9)))
        var draft = EventDraft(date: first, calendar: cal)
        draft.title = "三天出行"; draft.allDay = true; draft.start = first; draft.end = last
        let event = CalendarEvent(title: "", startAt: first, endAt: last)
        draft.apply(to: event, calendar: cal)
        XCTAssertEqual(cal.dateComponents([.day], from: event.startAt, to: event.endAt).day, 3)
        XCTAssertEqual(cal.component(.day, from: event.endAt), 10)
        XCTAssertEqual(event.endAt.timeIntervalSince(event.startAt), 71 * 3600, accuracy: 0.1)
        XCTAssertTrue(CalendarEngine.occurrences(events: [event], from: event.endAt, to: event.endAt.addingTimeInterval(3600), calendar: cal).isEmpty)
    }
}
