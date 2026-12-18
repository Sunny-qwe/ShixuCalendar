import XCTest
import SwiftData
import UserNotifications
@testable import ShixuCalendar

@MainActor final class SystemServicesTests: XCTestCase {
    // Backup tests create multiple stores, all retained for the test lifetime.
    private var containers: [ModelContainer] = []
    private func context() throws -> ModelContext {
        let schema = AppSchema.schema
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        containers.append(container)
        return container.mainContext
    }

    func testFullBackupPreservesRelationsRecurrenceAndPausedHistory() throws {
        let original = try context()
        let calendar = CalendarFolder(name: "工作", colorHex: "3978FF", isDefault: true)
        calendar.subscriptionURL = "https://example.com/calendar.ics"; calendar.lastSubscriptionSync = Date(timeIntervalSince1970: 1_800_000_000)
        original.insert(calendar)
        let event = CalendarEvent(title: "评审", startAt: Date(timeIntervalSince1970: 1_800_000_000), endAt: Date(timeIntervalSince1970: 1_800_003_600), calendarID: calendar.id)
        event.recurrence = "weekly"; event.recurrenceWeekdays = [2,4]; event.reminderMinutes = [0,15]; event.excludedDates = [event.startAt.addingTimeInterval(7 * 86400)]
        original.insert(event)
        let list = TaskList(name: "项目任务"); original.insert(list)
        let goal = Goal(title: "上线", dueAt: event.startAt); goal.progress = 0.4; original.insert(goal)
        let task = TodoItem(title: "准备需求", dueAt: event.startAt, priority: 3, listID: list.id); task.goalID = goal.id; original.insert(task)
        let subtask = TodoItem(title: "校对"); subtask.parentID = task.id; original.insert(subtask)
        let habit = Habit(title: "阅读", targetValue: 20, unit: "分钟"); habit.frequency = "weekly"; habit.weeklyTarget = 150; habit.pausedIntervals = [event.startAt, event.endAt]; habit.isPaused = true; habit.pausedAt = event.endAt; original.insert(habit); event.linkedHabitID = habit.id
        let entry = HabitEntry(habitID: habit.id, date: event.startAt, value: 15); original.insert(entry)
        original.insert(Milestone(goalID: goal.id, title: "评审通过", dueAt: event.endAt))
        original.insert(FocusSession(startAt: event.startAt, endAt: event.endAt, taskID: task.id))
        original.insert(ImportantDate(title: "生日", date: event.startAt))
        original.insert(AppNotice(title: "提醒", body: "检查资料", relatedID: event.id))
        try original.save()
        let data = try DataBackup.export(context: original)
        let restored = try context()
        XCTAssertEqual(try DataBackup.restore(data: data, into: restored), 12)
        let copied = try XCTUnwrap(restored.fetch(FetchDescriptor<CalendarEvent>()).first)
        XCTAssertEqual(copied.calendarID, calendar.id); XCTAssertEqual(copied.recurrenceWeekdays, [2,4]); XCTAssertEqual(copied.reminderMinutes, [0,15]); XCTAssertEqual(copied.excludedDates, event.excludedDates)
        XCTAssertEqual(copied.linkedHabitID, habit.id)
        let restoredCalendar = try XCTUnwrap(restored.fetch(FetchDescriptor<CalendarFolder>()).first)
        XCTAssertEqual(restoredCalendar.subscriptionURL, calendar.subscriptionURL); XCTAssertEqual(restoredCalendar.lastSubscriptionSync, calendar.lastSubscriptionSync)
        let copiedHabit = try XCTUnwrap(restored.fetch(FetchDescriptor<Habit>()).first)
        XCTAssertEqual(copiedHabit.pausedAt, habit.pausedAt); XCTAssertEqual(copiedHabit.pausedIntervals, habit.pausedIntervals)
        XCTAssertEqual(copiedHabit.frequency, "weekly"); XCTAssertEqual(copiedHabit.weeklyTarget, 150)
        let restoredTasks = try restored.fetch(FetchDescriptor<TodoItem>())
        XCTAssertEqual(restoredTasks.first { $0.id == subtask.id }?.parentID, task.id)
        XCTAssertEqual(restoredTasks.first { $0.id == task.id }?.goalID, goal.id)
        XCTAssertEqual(try DataBackup.restore(data: data, into: restored), 0, "Merging the same backup must not duplicate rows")
    }

    func testInvalidReplacementIsRejectedBeforeDeletingCurrentData() throws {
        let database = try context(); database.insert(TaskList(name: "保留清单")); try database.save()
        let invalid = DataBackup.Archive(records: [DataBackup.Record(entity: "event", id: UUID(), fields: ["startAt": "200", "endAt": "100"])])
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        XCTAssertThrowsError(try DataBackup.restore(data: encoder.encode(invalid), into: database, replace: true))
        XCTAssertEqual(try database.fetchCount(FetchDescriptor<TaskList>()), 1)
    }

    func testLocalReminderTriggerKeepsSelectedTimezoneAndSeconds() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9, minute: 15, second: 30)))
        let trigger = NotificationService.trigger(for: date, calendar: calendar)
        XCTAssertEqual(trigger.dateComponents.timeZone?.identifier, "Asia/Shanghai")
        XCTAssertEqual(trigger.dateComponents.hour, 9); XCTAssertEqual(trigger.dateComponents.second, 30)
        XCTAssertFalse(trigger.repeats)
    }

    func testCSVQuotesNewlinesAndCommas() throws {
        let database = try context(); let task = TodoItem(title: "校对,报告"); task.notes = "第一行\n\"第二行\""; database.insert(task); try database.save()
        let csv = try DataBackup.csvTasks(context: database)
        XCTAssertTrue(csv.contains("\"校对,报告\"")); XCTAssertTrue(csv.contains("\"第一行\n\"\"第二行\"\"\""))
    }

    func testAttachmentBackupAcrossEntitiesDoesNotOverwriteKeptFilesOnMerge() throws {
        let original = try context()
        try FileManager.default.createDirectory(at: AttachmentStore.directory, withIntermediateDirectories: true)
        let file = AttachmentStore.directory.appendingPathComponent(UUID().uuidString + "-report.txt")
        try Data("original".utf8).write(to: file)
        var cleanup = [file.path]
        defer { AttachmentStore.remove(cleanup) }
        let event = CalendarEvent(title: "资料", startAt: .now, endAt: .now.addingTimeInterval(3600)); event.attachmentPaths = [file.path]; original.insert(event)
        let task = TodoItem(title: "校对"); task.attachmentPaths = [file.path]; original.insert(task)
        let goal = Goal(title: "项目", dueAt: .now); goal.attachmentPaths = [file.path]; original.insert(goal)
        try original.save()
        let backup = try DataBackup.export(context: original)
        try Data("edited after backup".utf8).write(to: file)
        XCTAssertEqual(try DataBackup.restore(data: backup, into: original), 0)
        XCTAssertEqual(try Data(contentsOf: file), Data("edited after backup".utf8))
        let restored = try context()
        XCTAssertEqual(try DataBackup.restore(data: backup, into: restored), 3)
        let restoredEvent = try XCTUnwrap(restored.fetch(FetchDescriptor<CalendarEvent>()).first)
        let restoredTask = try XCTUnwrap(restored.fetch(FetchDescriptor<TodoItem>()).first)
        let restoredGoal = try XCTUnwrap(restored.fetch(FetchDescriptor<Goal>()).first)
        let newPath = try XCTUnwrap(restoredEvent.attachmentPaths.first); cleanup.append(newPath)
        XCTAssertNotEqual(newPath, file.path); XCTAssertEqual(restoredTask.attachmentPaths, [newPath]); XCTAssertEqual(restoredGoal.attachmentPaths, [newPath])
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: newPath)), Data("original".utf8))
    }

    func testSharedPayloadStripsLocalNamespaceAndRedactsBusyDetails() {
        let event = CalendarEvent(title: "个人会诊", startAt: .now, endAt: .now.addingTimeInterval(3600))
        event.externalID = "receivedShare.owner.calendar:meeting@example.local"; event.privacy = "仅忙闲"; event.notes = "敏感备注"; event.location = "医院"; event.participants = "家人"; event.tags = "病历"
        let hidden = CalendarEvent(title: "完全私密", startAt: event.startAt, endAt: event.endAt)
        let ics = SharingService.shareableICS([event, hidden], namespace: "receivedShare.owner.calendar")
        XCTAssertTrue(ics.contains("UID:meeting@example.local")); XCTAssertTrue(ics.contains("SUMMARY:忙碌"))
        for text in ["receivedShare", "个人会诊", "敏感备注", "医院", "家人", "病历", "完全私密"] { XCTAssertFalse(ics.contains(text), text) }
        XCTAssertEqual(event.title, "个人会诊"); XCTAssertEqual(event.location, "医院")
    }

    func testWeeklyHabitReminderStopsAfterQuantityTargetAndResumesNextWeek() throws {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0)); calendar.firstWeekday = 2
        let monday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12)))
        let tuesday = monday.addingTimeInterval(86400); let nextMonday = monday.addingTimeInterval(7 * 86400)
        let habit = Habit(title: "跑步"); habit.createdAt = monday.addingTimeInterval(-14 * 86400); habit.frequency = "weekly"; habit.weeklyTarget = 3; habit.reminderEnabled = true
        let entries = [HabitEntry(habitID: habit.id, date: monday.addingTimeInterval(-3600), value: 1), HabitEntry(habitID: habit.id, date: monday, value: 2)]
        XCTAssertFalse(NotificationService.shouldRemindHabit(habit, on: tuesday, entries: entries, now: monday, calendar: calendar))
        XCTAssertTrue(NotificationService.shouldRemindHabit(habit, on: nextMonday, entries: entries, now: monday, calendar: calendar))
        habit.pausedIntervals = [nextMonday, nextMonday.addingTimeInterval(86400)]
        XCTAssertFalse(NotificationService.shouldRemindHabit(habit, on: nextMonday.addingTimeInterval(2 * 86400), entries: entries, now: monday, calendar: calendar))
    }

    func testUpcomingHolidaySchedulesIncludeDayBeforeAndDayOf() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 8, minute: 0)))
        let both = NotificationService.upcomingHolidaySchedules(from: now, daysAhead: 3, mode: 2, hour: 9, calendar: calendar)
        XCTAssertTrue(both.contains { $0.names == ["平安夜"] && $0.daysBefore == 1 && $0.title == "明天是平安夜" })
        XCTAssertTrue(both.contains { $0.names == ["平安夜"] && $0.daysBefore == 0 && $0.title == "今天是平安夜" })
        XCTAssertTrue(both.contains { $0.names == ["圣诞节"] && $0.daysBefore == 1 && $0.title == "明天是圣诞节" })
        XCTAssertTrue(both.contains { $0.names == ["圣诞节"] && $0.daysBefore == 0 && $0.title == "今天是圣诞节" })
        let dayOfOnly = NotificationService.upcomingHolidaySchedules(from: now, daysAhead: 3, mode: 0, hour: 9, calendar: calendar)
        XCTAssertEqual(dayOfOnly.map(\.names), [["平安夜"], ["圣诞节"], ["节礼日"]])
        XCTAssertTrue(dayOfOnly.allSatisfy { $0.daysBefore == 0 })
    }

    func testAllDayEventTriggerUsesMorningAnchorInsteadOfMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 0, minute: 0)))
        let atStart = NotificationService.eventTriggerDate(start: start, isAllDay: true, offsetMinutes: 0, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day, .hour, .minute], from: atStart), DateComponents(year: 2026, month: 12, day: 25, hour: 9, minute: 0))
        let fifteenBefore = NotificationService.eventTriggerDate(start: start, isAllDay: true, offsetMinutes: 15, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fifteenBefore), DateComponents(year: 2026, month: 12, day: 25, hour: 8, minute: 45))
        let oneDayBefore = NotificationService.eventTriggerDate(start: start, isAllDay: true, offsetMinutes: 1440, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day, .hour, .minute], from: oneDayBefore), DateComponents(year: 2026, month: 12, day: 24, hour: 9, minute: 0))
    }

    func testGoalReminderTriggerDateRespectsLeadDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let due = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 18, minute: 0)))
        let before = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 10, minute: 0)))
        let trigger = try XCTUnwrap(NotificationService.goalReminderTriggerDate(dueAt: due, reminderDays: 1, now: before, calendar: calendar))
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day, .hour, .minute], from: trigger), DateComponents(year: 2026, month: 12, day: 24, hour: 9, minute: 0))
        let after = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 10, minute: 0)))
        XCTAssertNil(NotificationService.goalReminderTriggerDate(dueAt: due, reminderDays: 1, now: after, calendar: calendar))
    }

    func testNotificationDefaultsEnableHolidaysAndGoalsWhilePreservingOptOut() {
        let name = "SystemServicesTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        AppSettings.registerNotificationDefaults(in: defaults)
        XCTAssertTrue(defaults.bool(forKey: "holidayNotifications"))
        XCTAssertTrue(defaults.bool(forKey: "goalReminders"))
        XCTAssertEqual(defaults.integer(forKey: "holidayReminderMode"), 2)
        defaults.set(false, forKey: "holidayNotifications")
        AppSettings.registerNotificationDefaults(in: defaults)
        XCTAssertFalse(defaults.bool(forKey: "holidayNotifications"))
        XCTAssertTrue(defaults.bool(forKey: "showSensitiveNotifications"))
        XCTAssertTrue(defaults.bool(forKey: "overdueReminders"))
    }

    func testLunarImportantDateComputesNextLunarOccurrence() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        // 2025-01-29 is Lunar 正月初一 (Spring Festival 2025).
        let base = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 1, day: 29, hour: 12)))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12)))
        let next = ImportantDateMath.nextDate(for: base, yearly: true, isLunar: true, now: now, calendar: calendar)
        // Next 正月初一 after 2026-01-01 is 2026-02-17.
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: next), DateComponents(year: 2026, month: 2, day: 17))
    }

    func testDynamicBriefingBodyIncludesCountsAndHolidays() {
        let withHoliday = NotificationService.briefingBody(eventCount: 2, taskCount: 3, holidays: [CalendarHoliday(name: "冬至")], isMorning: true)
        XCTAssertTrue(withHoliday.contains("2 项日程"))
        XCTAssertTrue(withHoliday.contains("3 项待办"))
        XCTAssertTrue(withHoliday.contains("冬至"))
        let empty = NotificationService.briefingBody(eventCount: 0, taskCount: 0, holidays: [], isMorning: false)
        XCTAssertTrue(empty.contains("明天暂无日程和待办"))
    }
}
