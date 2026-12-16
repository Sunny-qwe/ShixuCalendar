import XCTest
@testable import ShixuCalendar

final class HabitWeeklyTests: XCTestCase {
    private var calendar: Calendar { var value = Calendar(identifier: .gregorian); value.timeZone = TimeZone(secondsFromGMT: 0)!; value.firstWeekday = 2; return value }
    private func day(_ day: Int, hour: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }
    private func habit(created: Int = 7, target: Int = 3) -> Habit { let value = Habit(title: "健身", unit: "次"); value.createdAt = day(created); value.frequency = "weekly"; value.weeklyTarget = target; return value }

    func testWeeklyQuantityCombinesSameDayRecordsAndIgnoresReminderWeekdays() {
        let habit = habit(); habit.weekdays = [2]
        let entries = [HabitEntry(habitID: habit.id, date: day(14,hour: 9), value: 1), HabitEntry(habitID: habit.id, date: day(14,hour: 10), value: 0.5), HabitEntry(habitID: habit.id, date: day(16,hour: 10), value: 1.5), HabitEntry(habitID: habit.id, date: day(17), value: 100), HabitEntry(habitID: habit.id, date: day(16), value: -100), HabitEntry(habitID: UUID(), date: day(16), value: 100)]
        let summary = HabitMath.weeklyStatus(habit, on: day(16), entries: entries, now: day(16,hour: 12), calendar: calendar)
        XCTAssertEqual(summary.value, 3); XCTAssertTrue(summary.completed); XCTAssertFalse(summary.closed)
    }
    func testUnfinishedCurrentWeekDoesNotBreakPreviousQualifyingStreak() {
        let habit = habit(created: 1)
        let entries = [HabitEntry(habitID: habit.id, date: day(8), value: 3), HabitEntry(habitID: habit.id, date: day(16), value: 1)]
        XCTAssertEqual(HabitMath.weeklyStreak(habit, entries: entries, now: day(16,hour: 12), calendar: calendar), 1)
        XCTAssertEqual(HabitMath.weeklyStreak(habit, entries: entries, now: day(21,hour: 12), calendar: calendar), 0)
        XCTAssertEqual(HabitMath.longestWeeklyStreak(habit, entries: entries, now: day(21,hour: 12), calendar: calendar), 1)
    }
    func testMonthlyRateUsesClosedWeeksAndDoesNotPrematurelyFailCurrentWeek() {
        let habit = habit(created: 1)
        let entries = [HabitEntry(habitID: habit.id, date: day(8), value: 3), HabitEntry(habitID: habit.id, date: day(15), value: 3)]
        let result = HabitMath.weeklyRate(habit, from: day(1), to: day(31,hour: 23), now: day(16,hour: 12), entries: entries, calendar: calendar)
        XCTAssertEqual(result.total, 1); XCTAssertEqual(result.completed, 1); XCTAssertEqual(result.fraction, 1)
        let firstWeekOnly = HabitMath.weeklyRate(habit, from: day(1), to: day(7), now: day(16), entries: entries, calendar: calendar)
        XCTAssertNil(firstWeekOnly.fraction, "The partial creation week is exempt, not a failed week")
    }
    func testPauseOverlappingOneDayExemptsWholeWeekAndPreservesStreak() {
        let habit = habit(created: 1); habit.pausedIntervals = [day(9),day(10)]
        let entries = [HabitEntry(habitID: habit.id, date: day(15), value: 3)]
        let paused = HabitMath.weeklyStatus(habit, on: day(12), entries: entries, now: day(21), calendar: calendar)
        XCTAssertEqual(paused.exemption, .paused); XCTAssertFalse(paused.eligible)
        XCTAssertEqual(HabitMath.weeklyStreak(habit, entries: entries, now: day(21), calendar: calendar), 1)
        let result = HabitMath.weeklyRate(habit, from: day(1), to: day(22), now: day(21), entries: entries, calendar: calendar)
        XCTAssertEqual(result.total, 1); XCTAssertEqual(result.completed, 1)
    }
    func testOpenPauseExemptsFutureWeeksButExclusiveResumeDoesNotExemptFollowingWeek() {
        let habit = habit(); HabitMath.togglePause(habit, now: day(10,hour: 13))
        XCTAssertTrue(HabitMath.weekHasPause(habit, interval: HabitMath.weekInterval(containing: day(21), calendar: calendar), calendar: calendar))
        HabitMath.togglePause(habit, now: day(14))
        XCTAssertFalse(HabitMath.weekHasPause(habit, interval: HabitMath.weekInterval(containing: day(14), calendar: calendar), calendar: calendar))
        XCTAssertTrue(HabitMath.weekHasPause(habit, interval: HabitMath.weekInterval(containing: day(13), calendar: calendar), calendar: calendar))
    }
    func testNoClosedWeeksProducesNoRateInsteadOfZeroPercent() {
        let habit = habit(created: 16)
        let rate = HabitMath.weeklyRate(habit, from: day(14), to: day(21), now: day(18), entries: [], calendar: calendar)
        XCTAssertEqual(rate.total, 0); XCTAssertNil(rate.fraction)
        XCTAssertEqual(HabitMath.weeklyStatus(habit, on: day(16), entries: [], now: day(18), calendar: calendar).exemption, .partialFirstWeek)
    }
    func testWeekStartHonorsAppCalendarAndLocalDaylightSaving() {
        var eastern = calendar; eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let sunday = eastern.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        let mondayWeek = HabitMath.weekInterval(containing: sunday, calendar: eastern)
        XCTAssertEqual(eastern.component(.day, from: mondayWeek.start), 2); XCTAssertEqual(eastern.component(.day, from: mondayWeek.end), 9)
        XCTAssertEqual(mondayWeek.duration, 167 * 3600)
        eastern.firstWeekday = 1
        XCTAssertEqual(eastern.component(.day, from: HabitMath.weekInterval(containing: sunday, calendar: eastern).start), 8)
    }
    func testEditingOrSplittingLinkedEventKeepsHabitAndTaskAssociations() {
        let event = CalendarEvent(title: "阅读", startAt: day(16,hour: 20), endAt: day(16,hour: 21)); event.linkedHabitID = UUID(); event.linkedTaskID = UUID()
        let draft = EventDraft(event: event, date: event.startAt, calendar: calendar)
        let split = CalendarEvent(title: "", startAt: event.startAt, endAt: event.endAt)
        draft.apply(to: split, calendar: calendar)
        XCTAssertEqual(split.linkedHabitID, event.linkedHabitID); XCTAssertEqual(split.linkedTaskID, event.linkedTaskID)
    }
}
