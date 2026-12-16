import XCTest
import SwiftData
@testable import ShixuCalendar

final class ProductivityTests: XCTestCase {
    private var calendar: Calendar { var result = Calendar(identifier: .gregorian); result.timeZone = TimeZone(secondsFromGMT: 0)!; return result }
    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))! }
    func testHabitStreakSkipsUnscheduledWeekend() {
        let habit = Habit(title: "工作日阅读"); habit.createdAt = date(2026, 12, 10); habit.weekdays = [2,3,4,5,6]
        let entries = [11,14,15].map { HabitEntry(habitID: habit.id, date: date(2026, 12, $0), value: 1) }
        XCTAssertEqual(HabitMath.streak(habit, entries: entries, now: date(2026, 12, 16), calendar: calendar), 3)
        XCTAssertEqual(HabitMath.longestStreak(habit, entries: entries, now: date(2026, 12, 16), calendar: calendar), 3)
    }
    func testMeasuredHabitCombinesDailyEntries() {
        let habit = Habit(title: "喝水", targetValue: 2000, unit: "毫升"); habit.createdAt = date(2026,12,15)
        let entries = [HabitEntry(habitID: habit.id, date: date(2026,12,15), value: 1200), HabitEntry(habitID: habit.id, date: date(2026,12,15, hour: 12), value: 800)]
        XCTAssertEqual(HabitMath.value(for: habit.id, on: date(2026,12,15), entries: entries, calendar: calendar), 2000)
        XCTAssertEqual(HabitMath.rate(habit, entries: entries, days: 7, now: date(2026,12,15), calendar: calendar), 1)
    }
    func testHabitPauseExcludesVacationFromStreakAndRate() {
        let habit = Habit(title: "阅读"); habit.createdAt = date(2026,12,10)
        HabitMath.togglePause(habit, now: date(2026,12,11)); HabitMath.togglePause(habit, now: date(2026,12,15))
        let entries = [10,15].map { HabitEntry(habitID: habit.id, date: date(2026,12,$0), value: 1) }
        XCTAssertFalse(HabitMath.isDue(habit, on: date(2026,12,14), calendar: calendar))
        XCTAssertEqual(HabitMath.streak(habit, entries: entries, now: date(2026,12,16), calendar: calendar), 2)
        XCTAssertEqual(HabitMath.rate(habit, entries: entries, days: 7, now: date(2026,12,15), calendar: calendar), 1)
    }
    func testLeapBirthdayClampsToFebruaryEnd() {
        XCTAssertEqual(ImportantDateMath.nextDate(for: date(2024,2,29), yearly: true, now: date(2027,1,1), calendar: calendar), date(2027,2,28))
        XCTAssertEqual(ImportantDateMath.nextDate(for: date(2024,2,29), yearly: true, now: date(2027,3,1), calendar: calendar), date(2028,2,29))
    }
    func testAnniversaryTodayDoesNotAdvanceToNextYear() {
        XCTAssertEqual(ImportantDateMath.nextDate(for: date(2000,12,16), yearly: true, now: date(2026,12,16,hour: 14), calendar: calendar), date(2026,12,16))
    }
    func testFocusStatisticsExcludePauseDurationAndClipAcrossMidnight() {
        let session = FocusSession(startAt: date(2026,12,15,hour: 23), endAt: date(2026,12,16,hour: 1)); session.durationMinutes = 60
        XCTAssertEqual(StatisticsMath.focusMinutes(session, from: date(2026,12,16), to: date(2026,12,17)), 30, accuracy: 0.001)
        session.kind = "break"
        XCTAssertEqual(StatisticsMath.focusMinutes(session, from: date(2026,12,16), to: date(2026,12,17)), 0)
    }
    func testCompletionRateIgnoresCancelledDeletedAndChildren() {
        let done = TodoItem(title: "done"); done.status = "completed"
        let pending = TodoItem(title: "pending")
        let cancelled = TodoItem(title: "cancelled"); cancelled.status = "cancelled"
        let deleted = TodoItem(title: "deleted"); deleted.deletedAt = Date()
        let child = TodoItem(title: "child"); child.parentID = done.id
        XCTAssertEqual(StatisticsMath.completedRate(tasks: [done,pending,cancelled,deleted,child]), 0.5)
    }
    func testAllDayEventEditDoesNotExtendExclusiveEndDate() {
        let original = CalendarEvent(title: "假期", startAt: date(2026,12,16), endAt: date(2026,12,19)); original.isAllDay = true; original.timeZoneID = "UTC"
        let draft = EventDraft(event: original, date: original.startAt)
        XCTAssertEqual(draft.end, date(2026,12,18))
        let edited = CalendarEvent(title: "", startAt: original.startAt, endAt: original.endAt)
        draft.apply(to: edited, calendar: calendar)
        XCTAssertEqual(edited.startAt, original.startAt)
        XCTAssertEqual(edited.endAt, original.endAt)
    }
    func testAllDayEventNormalizesUsingEventTimeZone() {
        var eastern = calendar; eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let start = eastern.date(from: DateComponents(year: 2026,month: 3,day: 8))!
        let end = eastern.date(byAdding: .day, value: 1, to: start)!
        let original = CalendarEvent(title: "春日", startAt: start, endAt: end); original.timeZoneID = eastern.timeZone.identifier; original.isAllDay = true
        let draft = EventDraft(event: original, date: start); draft.apply(to: original, calendar: calendar)
        XCTAssertEqual(original.startAt, start); XCTAssertEqual(original.endAt, end); XCTAssertEqual(end.timeIntervalSince(start), 23 * 3600)
    }
    func testDateOnlyRecurrenceEndIncludesWholeLocalDayAcrossDaylightSaving() {
        var eastern = calendar; eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let start = eastern.date(from: DateComponents(year: 2026,month: 3,day: 1,hour: 18))!
        let selectedEnd = eastern.date(from: DateComponents(year: 2026,month: 3,day: 8))!
        let nextDay = eastern.date(from: DateComponents(year: 2026,month: 3,day: 9))!
        var draft = EventDraft(date: start); draft.timeZoneID = eastern.timeZone.identifier; draft.recurrence = "weekly"; draft.ending = "date"; draft.repeatEnd = selectedEnd
        let event = CalendarEvent(title: "每周复盘", startAt: start, endAt: start.addingTimeInterval(3600))
        draft.apply(to: event, calendar: calendar)
        XCTAssertEqual(event.recurrenceEnd, nextDay.addingTimeInterval(-1))
        XCTAssertEqual(event.recurrenceEnd!.timeIntervalSince(selectedEnd), 23 * 3600 - 1)
    }
    func testPlannerMergesOverlappingBusyBlocks() {
        let day = date(2026,12,16)
        let a = CalendarEvent(title: "A", startAt: date(2026,12,16,hour: 9), endAt: date(2026,12,16,hour: 11))
        let b = CalendarEvent(title: "B", startAt: date(2026,12,16,hour: 10), endAt: date(2026,12,16,hour: 12))
        let periods = OfflinePlanner.freePeriods(from: day, days: 1, events: [a,b], workdays: [4], workStart: 9, workEnd: 18, calendar: calendar)
        XCTAssertEqual(periods.count, 1); XCTAssertEqual(periods[0].start, date(2026,12,16,hour: 12)); XCTAssertEqual(periods[0].end, date(2026,12,16,hour: 18))
    }
    func testPlannerReservesProposedSlotsInPriorityOrder() {
        let low = TodoItem(title: "低优先级", priority: 0); low.estimatedMinutes = 60
        let high = TodoItem(title: "紧急", priority: 3); high.estimatedMinutes = 60
        let proposals = OfflinePlanner.suggestions(tasks: [low,high], events: [], from: date(2026,12,16), days: 1, workdays: [4], workStart: 9, workEnd: 18, calendar: calendar)
        XCTAssertEqual(proposals.map(\.task.id), [high.id,low.id]); XCTAssertEqual(proposals[0].end, proposals[1].start)
    }
    func testPlannerSkipsTaskAlreadyScheduledAsRecurringEvent() {
        let task = TodoItem(title: "阅读")
        let recurring = CalendarEvent(title: "阅读", startAt: date(2026,12,9,hour: 9), endAt: date(2026,12,9,hour: 10)); recurring.recurrence = "weekly"; recurring.linkedTaskID = task.id; recurring.timeZoneID = "UTC"
        let proposals = OfflinePlanner.suggestions(tasks: [task], events: [recurring], from: date(2026,12,16), days: 1, workdays: [4], workStart: 9, workEnd: 18, calendar: calendar)
        XCTAssertTrue(proposals.isEmpty)
    }
    func testAttachmentImportFailureRollsBackWholeBatch() throws {
        let manager = FileManager.default, folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let source = folder.appendingPathComponent("notes.txt"); try Data("notes".utf8).write(to: source)
        let before = Set((try? manager.contentsOfDirectory(atPath: AttachmentStore.directory.path)) ?? [])
        XCTAssertThrowsError(try AttachmentStore.importFiles([source, folder], existingCount: 0))
        XCTAssertEqual(Set((try? manager.contentsOfDirectory(atPath: AttachmentStore.directory.path)) ?? []), before)
    }
    @MainActor func testAttachmentRemovalKeepsFilesReferencedByOtherEntities() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        try Data("shared attachment".utf8).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let paths = try AttachmentStore.importFiles([source], existingCount: 0)
        defer { AttachmentStore.remove(paths) }
        let container = try ModelContainer(for: AppSchema.schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]), context = container.mainContext
        let task = TodoItem(title: "任务"), goal = Goal(title: "项目", dueAt: Date())
        task.attachmentPaths = paths; goal.attachmentPaths = paths; context.insert(task); context.insert(goal); try context.save()
        task.attachmentPaths = []; try context.save(); AttachmentStore.removeIfUnreferenced(paths, context: context)
        XCTAssertNotNil(AttachmentStore.url(for: paths[0]))
        goal.attachmentPaths = []; try context.save(); AttachmentStore.removeIfUnreferenced(paths, context: context)
        XCTAssertNil(AttachmentStore.url(for: paths[0]))
    }
    @MainActor func testExpiredFocusRestoresExactSegmentsAndDoesNotDuplicateOnRelaunch() throws {
        let suite = "ProductivityTests." + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let start = Date().addingTimeInterval(-120), segmentStart = start.addingTimeInterval(60), end = start.addingTimeInterval(90)
        defaults.set("focus", forKey: "focus.phase"); defaults.set(true, forKey: "focus.running"); defaults.set(60.0, forKey: "focus.planned"); defaults.set(30.0, forKey: "focus.accumulated"); defaults.set(start, forKey: "focus.first"); defaults.set(segmentStart, forKey: "focus.segment"); defaults.set(end, forKey: "focus.deadline"); defaults.set([start,start.addingTimeInterval(30),segmentStart], forKey: "focus.intervals")
        let container = try ModelContainer(for: AppSchema.schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]), context = container.mainContext
        let timer = FocusTimerState(defaults: defaults); try timer.reconcile(context: context)
        let sessions = try context.fetch(FetchDescriptor<FocusSession>())
        XCTAssertEqual(sessions.count, 2); XCTAssertEqual(sessions.reduce(0) { $0 + $1.durationMinutes }, 1, accuracy: 0.001); XCTAssertFalse(timer.hasStarted)
        try FocusTimerState(defaults: defaults).reconcile(context: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FocusSession>()), 2)
    }
}
