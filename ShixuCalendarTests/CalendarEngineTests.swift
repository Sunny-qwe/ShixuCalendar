import XCTest
import SwiftData
@testable import ShixuCalendar

final class CalendarEngineTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; c.firstWeekday = 1; return c
    }
    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, calendar c: Calendar? = nil) -> Date {
        (c ?? calendar).date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testMidnightExclusiveBoundaryAndCrossDayEvent() {
        let event = CalendarEvent(title: "跨日", startAt: date(2026, 12, 16, 23), endAt: date(2026, 12, 18))
        XCTAssertEqual(CalendarEngine.occurrences(events: [event], from: date(2026, 12, 17), to: date(2026, 12, 18), calendar: calendar).count, 1)
        XCTAssertTrue(CalendarEngine.occurrences(events: [event], from: date(2026, 12, 18), to: date(2026, 12, 19), calendar: calendar).isEmpty)
    }

    func testDailyCountIncludesExcludedInstances() {
        let event = CalendarEvent(title: "重复", startAt: date(2026, 12, 16, 9), endAt: date(2026, 12, 16, 10))
        event.timeZoneID = "Asia/Shanghai"; event.recurrence = "daily"; event.recurrenceCount = 3; event.excludedDates = [date(2026, 12, 17, 9)]
        let result = CalendarEngine.occurrences(events: [event], from: date(2026, 12, 16), to: date(2027, 1, 1), calendar: calendar)
        XCTAssertEqual(result.map { calendar.component(.day, from: $0.start) }, [16,18])
    }

    func testRecurrenceUntilIsInclusiveExactInstant() {
        let event = CalendarEvent(title: "精确结束", startAt: date(2026, 12, 16, 9), endAt: date(2026, 12, 16, 10))
        event.timeZoneID = "Asia/Shanghai"; event.recurrence = "daily"; event.recurrenceEnd = date(2026, 12, 18, 8)
        let result = CalendarEngine.occurrences(events: [event], from: date(2026, 12, 16), to: date(2026, 12, 20), calendar: calendar)
        XCTAssertEqual(result.map { calendar.component(.day, from: $0.start) }, [16,17])
        event.recurrenceEnd = date(2026, 12, 18, 9)
        XCTAssertEqual(CalendarEngine.occurrences(events: [event], from: date(2026, 12, 16), to: date(2026, 12, 20), calendar: calendar).count, 3)
    }

    func testMonthlyDayThirtyOneSkipsShortMonths() {
        let event = CalendarEvent(title: "月末", startAt: date(2026, 1, 31, 9), endAt: date(2026, 1, 31, 10))
        event.timeZoneID = "Asia/Shanghai"; event.recurrence = "monthly"; event.recurrenceCount = 3
        let result = CalendarEngine.occurrences(events: [event], from: date(2026, 1, 1), to: date(2026, 7, 1), calendar: calendar)
        XCTAssertEqual(result.map { calendar.component(.month, from: $0.start) }, [1,3,5])
    }

    func testSecondMondayOfMonth() {
        let event = CalendarEvent(title: "月会", startAt: date(2026, 1, 12, 9), endAt: date(2026, 1, 12, 10))
        event.timeZoneID = "Asia/Shanghai"; event.recurrence = "monthly"; event.recurrenceMonthOrdinal = 2; event.recurrenceWeekdays = [2]
        let result = CalendarEngine.occurrences(events: [event], from: date(2026, 2, 1), to: date(2026, 4, 1), calendar: calendar)
        XCTAssertEqual(result.map { calendar.component(.day, from: $0.start) }, [9,9])
    }

    func testLastFridayOfMonth() {
        let event = CalendarEvent(title: "复盘", startAt: date(2026, 1, 30, 9), endAt: date(2026, 1, 30, 10))
        event.timeZoneID = "Asia/Shanghai"; event.recurrence = "monthly"; event.recurrenceMonthOrdinal = -1; event.recurrenceWeekdays = [6]
        let result = CalendarEngine.occurrences(events: [event], from: date(2026, 2, 1), to: date(2026, 3, 1), calendar: calendar)
        XCTAssertEqual(result.map { calendar.component(.day, from: $0.start) }, [27])
    }

    func testBiweeklyCombinationUnaffectedByUIWeekStart() {
        let event = CalendarEvent(title: "隔周", startAt: date(2026, 12, 14, 9), endAt: date(2026, 12, 14, 10))
        event.timeZoneID = "Asia/Shanghai"; event.recurrence = "weekly"; event.recurrenceInterval = 2; event.recurrenceWeekdays = [2,4]
        let a = CalendarEngine.occurrences(events: [event], from: date(2026, 12, 14), to: date(2027, 1, 1), calendar: calendar)
        var monday = calendar; monday.firstWeekday = 2
        let b = CalendarEngine.occurrences(events: [event], from: date(2026, 12, 14), to: date(2027, 1, 1), calendar: monday)
        XCTAssertEqual(a.map(\.start), b.map(\.start))
        XCTAssertEqual(a.map { calendar.component(.day, from: $0.start) }, [14,16,28,30])
    }

    func testLeapDayYearlyRule() {
        let event = CalendarEvent(title: "闰日", startAt: date(2024, 2, 29, 9), endAt: date(2024, 2, 29, 10))
        event.timeZoneID = "Asia/Shanghai"; event.recurrence = "yearly"
        let result = CalendarEngine.occurrences(events: [event], from: date(2025, 1, 1), to: date(2029, 1, 1), calendar: calendar)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(calendar.component(.year, from: result[0].start), 2028)
    }

    func testDailyRecurrencePreservesWallClockAcrossDST() {
        var eastern = calendar; eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let event = CalendarEvent(title: "晨会", startAt: date(2026, 3, 7, 9, calendar: eastern), endAt: date(2026, 3, 7, 10, calendar: eastern))
        event.timeZoneID = eastern.timeZone.identifier; event.recurrence = "daily"; event.recurrenceCount = 3
        let result = CalendarEngine.occurrences(events: [event], from: date(2026, 3, 7, calendar: eastern), to: date(2026, 3, 10, calendar: eastern), calendar: eastern)
        XCTAssertEqual(result.map { eastern.component(.hour, from: $0.start) }, [9,9,9])
        XCTAssertEqual(result[1].start.timeIntervalSince(result[0].start), 23 * 3600, accuracy: 1)
    }

    func testAllDayDurationUsesCalendarDaysAcrossDST() {
        var eastern = calendar; eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let event = CalendarEvent(title: "全天", startAt: date(2026, 3, 7, calendar: eastern), endAt: date(2026, 3, 8, calendar: eastern))
        event.timeZoneID = eastern.timeZone.identifier; event.isAllDay = true; event.recurrence = "daily"
        let result = CalendarEngine.occurrences(events: [event], from: date(2026, 3, 8, calendar: eastern), to: date(2026, 3, 9, calendar: eastern), calendar: eastern)
        XCTAssertEqual(result.count, 1); XCTAssertEqual(result[0].end, date(2026, 3, 9, calendar: eastern))
        XCTAssertEqual(result[0].end.timeIntervalSince(result[0].start), 23 * 3600, accuracy: 1)
    }

    func testConflictDoesNotIncludeTouchingIntervalsOrFreeEvents() {
        let a = CalendarEvent(title: "A", startAt: date(2026, 12, 16, 9), endAt: date(2026, 12, 16, 10))
        let b = CalendarEvent(title: "B", startAt: date(2026, 12, 16, 10), endAt: date(2026, 12, 16, 11))
        let c = CalendarEvent(title: "C", startAt: date(2026, 12, 16, 9, 30), endAt: date(2026, 12, 16, 10, 30))
        let d = CalendarEvent(title: "D", startAt: date(2026, 12, 16, 9, 30), endAt: date(2026, 12, 16, 10, 30)); d.availability = "空闲"
        XCTAssertEqual(CalendarEngine.conflicts(for: a, events: [a,b,c,d], calendar: calendar).map { $0.event.id }, [c.id])
    }

    func testCalendarGridContainsWholeWeeksAndRespectsFirstWeekday() {
        let days = CalendarEngine.monthDays(containing: date(2026, 11, 19), calendar: calendar)
        XCTAssertEqual(days.count % 7, 0); XCTAssertEqual(calendar.component(.weekday, from: days[0]), 1)
        XCTAssertEqual(days.filter { calendar.component(.month, from: $0) == 11 }.count, 30)
    }

    func testIndirectOverlapChainUsesConsistentLanes() {
        let a = CalendarEvent(title: "A", startAt: date(2026, 12, 16, 9), endAt: date(2026, 12, 16, 10))
        let b = CalendarEvent(title: "B", startAt: date(2026, 12, 16, 9, 30), endAt: date(2026, 12, 16, 10, 30))
        let c = CalendarEvent(title: "C", startAt: date(2026, 12, 16, 10), endAt: date(2026, 12, 16, 11))
        let items = [a,b,c].map { EventOccurrence(event: $0, start: $0.startAt, end: $0.endAt) }
        let lanes = CalendarEngine.lanes(for: items)
        XCTAssertEqual(items.compactMap { lanes[$0.id]?.count }, [2,2,2])
        XCTAssertEqual(lanes[items[0].id]?.index, lanes[items[2].id]?.index)
        XCTAssertNotEqual(lanes[items[0].id]?.index, lanes[items[1].id]?.index)
    }

    func testMovingSeriesAcrossSpringDSTKeepsWallTimeAndMovesExceptions() throws {
        var eastern = calendar; eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let event = CalendarEvent(title: "晨会", startAt: date(2026, 1, 5, 9, calendar: eastern), endAt: date(2026, 1, 5, 10, calendar: eastern))
        event.timeZoneID = eastern.timeZone.identifier; event.recurrence = "daily"; event.externalID = "daily-series"
        event.excludedDates = [date(2026, 3, 9, 9, calendar: eastern), date(2026, 3, 10, 9, calendar: eastern)]
        event.recurrenceEnd = date(2026, 3, 11, 9, calendar: eastern)
        let override = CalendarEvent(title: "推迟的会议", startAt: date(2026, 3, 9, 11, calendar: eastern), endAt: date(2026, 3, 9, 12, calendar: eastern))
        override.timeZoneID = eastern.timeZone.identifier; override.seriesID = event.id; override.externalID = "daily-series;RECURRENCE-ID=20260309T130000Z"
        let unrelated = CalendarEvent(title: "独立安排", startAt: date(2026, 3, 9, 15, calendar: eastern), endAt: date(2026, 3, 9, 16, calendar: eastern))
        let originalUnrelatedStart = unrelated.startAt
        let records = [event, override, unrelated]
        try CalendarEngine.moveSeries(event, occurrenceStart: date(2026, 3, 7, 9, calendar: eastern), to: date(2026, 3, 8, 9, calendar: eastern), events: records)
        XCTAssertEqual(event.startAt, date(2026, 1, 6, 9, calendar: eastern))
        XCTAssertEqual(event.endAt, date(2026, 1, 6, 10, calendar: eastern))
        XCTAssertEqual(event.excludedDates, [date(2026, 3, 10, 9, calendar: eastern), date(2026, 3, 11, 9, calendar: eastern)])
        XCTAssertEqual(event.recurrenceEnd, date(2026, 3, 12, 9, calendar: eastern))
        XCTAssertEqual(override.startAt, date(2026, 3, 10, 11, calendar: eastern)); XCTAssertEqual(override.endAt, date(2026, 3, 10, 12, calendar: eastern))
        XCTAssertEqual(override.externalID, "daily-series;RECURRENCE-ID=20260310T130000Z"); XCTAssertEqual(override.seriesID, event.id)
        XCTAssertEqual(unrelated.startAt, originalUnrelatedStart); XCTAssertTrue(records.allSatisfy { $0.deletedAt == nil })
        let result = CalendarEngine.occurrences(events: records, from: date(2026, 3, 10, calendar: eastern), to: date(2026, 3, 11, calendar: eastern), calendar: eastern)
        XCTAssertEqual(result.filter { $0.event.id == override.id }.count, 1)
        XCTAssertFalse(result.contains { $0.event.id == event.id }, "The moved exception must still exclude its original instance")
    }

    func testMovingSeriesAcrossAutumnDSTDoesNotAddAnHour() throws {
        var eastern = calendar; eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let event = CalendarEvent(title: "固定九点", startAt: date(2026, 7, 1, 9, calendar: eastern), endAt: date(2026, 7, 1, 10, calendar: eastern))
        event.timeZoneID = eastern.timeZone.identifier; event.recurrence = "daily"
        try CalendarEngine.moveSeries(event, occurrenceStart: date(2026, 10, 31, 9, calendar: eastern), to: date(2026, 11, 1, 9, calendar: eastern), events: [event])
        XCTAssertEqual(event.startAt, date(2026, 7, 2, 9, calendar: eastern)); XCTAssertEqual(event.endAt, date(2026, 7, 2, 10, calendar: eastern))
    }

    func testMovingWeeklySeriesRotatesSelectedWeekdaysAndPreservesAllDaySpan() throws {
        var eastern = calendar; eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let event = CalendarEvent(title: "全天安排", startAt: date(2026, 3, 7, calendar: eastern), endAt: date(2026, 3, 9, calendar: eastern))
        event.timeZoneID = eastern.timeZone.identifier; event.isAllDay = true; event.recurrence = "weekly"; event.recurrenceWeekdays = [2,7]
        try CalendarEngine.moveSeries(event, occurrenceStart: event.startAt, to: date(2026, 3, 8, calendar: eastern), events: [event])
        XCTAssertEqual(event.startAt, date(2026, 3, 8, calendar: eastern)); XCTAssertEqual(event.endAt, date(2026, 3, 10, calendar: eastern))
        XCTAssertEqual(event.recurrenceWeekdays, [3,1]); XCTAssertEqual(event.endAt.timeIntervalSince(event.startAt), 47 * 3600, accuracy: 1)
    }

    func testMovingOneExceptionKeepsItsOriginalRecurrenceIdentityAndParent() throws {
        let parent = CalendarEvent(title: "原系列", startAt: date(2026, 12, 16, 9), endAt: date(2026, 12, 16, 10))
        parent.timeZoneID = "Asia/Shanghai"; parent.recurrence = "daily"; parent.excludedDates = [date(2026, 12, 17, 9)]
        let item = CalendarEvent(title: "已改的单次", startAt: date(2026, 12, 17, 11), endAt: date(2026, 12, 17, 12))
        item.timeZoneID = "Asia/Shanghai"; item.seriesID = parent.id; item.externalID = "series;RECURRENCE-ID=20261217T010000Z"
        try CalendarEngine.moveSeries(item, occurrenceStart: item.startAt, to: date(2026, 12, 18, 13), events: [parent,item])
        XCTAssertEqual(item.startAt, date(2026, 12, 18, 13)); XCTAssertEqual(item.endAt, date(2026, 12, 18, 14))
        XCTAssertEqual(item.externalID, "series;RECURRENCE-ID=20261217T010000Z"); XCTAssertEqual(item.seriesID, parent.id)
        XCTAssertEqual(parent.startAt, date(2026, 12, 16, 9)); XCTAssertEqual(parent.excludedDates, [date(2026, 12, 17, 9)])
    }

    func testInvalidLinkedRecordRejectsSeriesMoveBeforeAnyMutation() {
        let event = CalendarEvent(title: "系列", startAt: date(2026, 12, 16, 9), endAt: date(2026, 12, 16, 10)); event.recurrence = "daily"
        let invalid = CalendarEvent(title: "异常记录", startAt: date(2026, 12, 17, 11), endAt: date(2026, 12, 17, 10)); invalid.seriesID = event.id
        let original = event.startAt
        XCTAssertThrowsError(try CalendarEngine.moveSeries(event, occurrenceStart: original, to: date(2026, 12, 18, 9), events: [event,invalid]))
        XCTAssertEqual(event.startAt, original); XCTAssertEqual(invalid.startAt, date(2026, 12, 17, 11))
    }

    func testMonthSwipeAcceptsShortDragAndQuickFlick() {
        XCTAssertEqual(CalendarHomeView.monthSwipeAmount(
            translation: CGSize(width: -36, height: 8),
            predictedEndTranslation: CGSize(width: -40, height: 10)), 1)
        XCTAssertEqual(CalendarHomeView.monthSwipeAmount(
            translation: CGSize(width: 18, height: 4),
            predictedEndTranslation: CGSize(width: 130, height: 20)), -1)
        XCTAssertNil(CalendarHomeView.monthSwipeAmount(
            translation: CGSize(width: -20, height: 60),
            predictedEndTranslation: CGSize(width: -30, height: 180)))
        XCTAssertNil(CalendarHomeView.monthSwipeAmount(
            translation: CGSize(width: -12, height: 2),
            predictedEndTranslation: CGSize(width: -30, height: 5)))
    }
}
