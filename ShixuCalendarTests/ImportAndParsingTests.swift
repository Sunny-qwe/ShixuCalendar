import XCTest
import SwiftData
@testable import ShixuCalendar

@MainActor final class ImportAndParsingTests: XCTestCase {
    // A context must not outlive its container; each test owns its stores.
    private var containers: [ModelContainer] = []
    private func context() throws -> ModelContext {
        let schema = AppSchema.schema
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        containers.append(container)
        return container.mainContext
    }
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12))! }

    func testICSUnicodeEscapesTimezoneRecurrenceAndAlarmsRoundTrip() throws {
        let event = CalendarEvent(title: String(repeating: "会议，复盘；", count: 30), startAt: now, endAt: now.addingTimeInterval(3600))
        event.timeZoneID = "Asia/Shanghai"; event.notes = "第一行\n第二行 \\ 文件路径"; event.location = "A, B; C"; event.recurrence = "weekly"; event.recurrenceWeekdays = [2,4]; event.recurrenceCount = 5; event.reminderMinutes = [0,15,1440]
        let text = ICSService.export(events: [event])
        for line in text.components(separatedBy: "\r\n") { XCTAssertLessThanOrEqual(line.utf8.count, 75) }
        let db = try context()
        XCTAssertEqual(try ICSService.importEvents(from: text, into: db), 1)
        let copy = try XCTUnwrap(db.fetch(FetchDescriptor<CalendarEvent>()).first)
        XCTAssertEqual(copy.title, event.title); XCTAssertEqual(copy.notes, event.notes); XCTAssertEqual(copy.location, event.location); XCTAssertEqual(copy.startAt, event.startAt); XCTAssertEqual(copy.recurrenceWeekdays, [2,4]); XCTAssertEqual(copy.recurrenceCount, 5); XCTAssertEqual(copy.reminderMinutes, [0,15,1440]); XCTAssertEqual(copy.timeZoneID, "Asia/Shanghai")
        _ = try ICSService.importEvents(from: text, into: db)
        XCTAssertEqual(try db.fetchCount(FetchDescriptor<CalendarEvent>()), 1, "Re-import of the same UID must update rather than duplicate")
    }

    func testICSRejectsUnsupportedRuleWithoutPartialImport() throws {
        let db = try context()
        let text = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:a\r\nDTSTART:20261216T090000Z\r\nDTEND:20261216T100000Z\r\nRRULE:FREQ=HOURLY\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        XCTAssertThrowsError(try ICSService.importEvents(from: text, into: db))
        XCTAssertEqual(try db.fetchCount(FetchDescriptor<CalendarEvent>()), 0)
    }

    func testAllDayICSExclusiveEnd() throws {
        let db = try context()
        let text = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:holiday\r\nDTSTART;VALUE=DATE:20261225\r\nDTEND;VALUE=DATE:20261227\r\nX-SHIXU-TIMEZONE:Asia/Shanghai\r\nSUMMARY:假期\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        _ = try ICSService.importEvents(from: text, into: db)
        let event = try XCTUnwrap(db.fetch(FetchDescriptor<CalendarEvent>()).first)
        XCTAssertTrue(event.isAllDay); XCTAssertEqual(calendar.dateComponents([.day], from: event.startAt, to: event.endAt).day, 2)
        XCTAssertTrue(CalendarEngine.occurrences(events: [event], from: event.endAt, to: event.endAt.addingTimeInterval(86400), calendar: calendar).isEmpty)
    }

    func testRecurrenceOverrideExcludesOriginalInstance() throws {
        let db = try context()
        let text = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:repeat\r\nDTSTART:20261216T090000Z\r\nDTEND:20261216T100000Z\r\nRRULE:FREQ=DAILY;COUNT=3\r\nSUMMARY:原安排\r\nEND:VEVENT\r\nBEGIN:VEVENT\r\nUID:repeat\r\nRECURRENCE-ID:20261217T090000Z\r\nDTSTART:20261217T110000Z\r\nDTEND:20261217T120000Z\r\nSUMMARY:修改的安排\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        XCTAssertEqual(try ICSService.importEvents(from: text, into: db), 2)
        let events = try db.fetch(FetchDescriptor<CalendarEvent>())
        let utc = TimeZone(secondsFromGMT: 0)!
        var c = calendar; c.timeZone = utc
        let begin = c.date(from: DateComponents(year: 2026, month: 12, day: 16))!
        let result = CalendarEngine.occurrences(events: events, from: begin, to: begin.addingTimeInterval(3 * 86400), calendar: c)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.map { c.component(.hour, from: $0.start) }, [9,11,9])
    }

    func testSubscriptionRefreshIsolatesCalendarsAndKeepsPersonalEvents() throws {
        let db = try context()
        let first = CalendarFolder(name: "假日 A", colorHex: "55CBB3"); first.subscriptionURL = "https://example.com/a.ics"; db.insert(first)
        let second = CalendarFolder(name: "假日 B", colorHex: "3978FF"); second.subscriptionURL = "https://example.com/b.ics"; db.insert(second)
        let personal = CalendarEvent(title: "个人安排", startAt: now, endAt: now.addingTimeInterval(3600)); personal.externalID = "same"; db.insert(personal)
        let localInFeed = CalendarEvent(title: "在订阅分组手动创建", startAt: now, endAt: now.addingTimeInterval(3600), calendarID: first.id); db.insert(localInFeed)
        try db.save()
        func feed(_ items: [(String, String)]) -> String {
            "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n" + items.map { "BEGIN:VEVENT\r\nUID:\($0.0)\r\nDTSTART:20261216T090000Z\r\nDTEND:20261216T100000Z\r\nSUMMARY:\($0.1)\r\nEND:VEVENT\r\n" }.joined() + "END:VCALENDAR\r\n"
        }
        let firstNamespace = CalendarSubscriptionService.namespace(for: first.id)
        let secondNamespace = CalendarSubscriptionService.namespace(for: second.id)
        _ = try ICSService.importEvents(from: feed([("same", "A 原始"), ("removed", "即将移除")]), into: db, namespace: firstNamespace, calendarID: first.id, replaceMissing: true)
        _ = try ICSService.importEvents(from: feed([("same", "B 的安排")]), into: db, namespace: secondNamespace, calendarID: second.id, replaceMissing: true)
        let originalID = try XCTUnwrap(db.fetch(FetchDescriptor<CalendarEvent>()).first { $0.externalID == firstNamespace + ":same" }).id
        _ = try ICSService.importEvents(from: feed([("same", "A 已更新")]), into: db, namespace: firstNamespace, calendarID: first.id, replaceMissing: true)
        let all = try db.fetch(FetchDescriptor<CalendarEvent>())
        let updated = try XCTUnwrap(all.first { $0.externalID == firstNamespace + ":same" })
        XCTAssertEqual(updated.id, originalID); XCTAssertEqual(updated.title, "A 已更新"); XCTAssertEqual(updated.calendarID, first.id)
        XCTAssertNotNil(all.first { $0.externalID == firstNamespace + ":removed" }?.deletedAt)
        XCTAssertEqual(all.first { $0.externalID == secondNamespace + ":same" }?.title, "B 的安排")
        XCTAssertEqual(personal.title, "个人安排"); XCTAssertNil(personal.deletedAt); XCTAssertNil(localInFeed.deletedAt)
        XCTAssertEqual(all.count, 5)
        let malformed = feed([("same", "不应写入")]).replacingOccurrences(of: "END:VCALENDAR", with: "")
        XCTAssertThrowsError(try ICSService.importEvents(from: malformed, into: db, namespace: firstNamespace, calendarID: first.id, replaceMissing: true))
        XCTAssertEqual(updated.title, "A 已更新"); XCTAssertNil(updated.deletedAt)
    }

    func testSubscriptionURLValidation() throws {
        XCTAssertEqual(try CalendarSubscriptionService.validatedURL(" https://example.com/calendar.ics?key=abc#section " ).absoluteString, "https://example.com/calendar.ics?key=abc")
        for address in ["http://example.com/feed.ics", "file:///tmp/feed.ics", "https://user:pass@example.com/feed.ics", "not a URL"] {
            XCTAssertThrowsError(try CalendarSubscriptionService.validatedURL(address))
        }
    }

    func testSubscriptionRecurrenceOverrideKeepsNamespacedSeries() throws {
        let db = try context()
        let folder = CalendarFolder(name: "团队", colorHex: "3978FF"); folder.subscriptionURL = "https://example.com/feed.ics"; db.insert(folder)
        let namespace = CalendarSubscriptionService.namespace(for: folder.id)
        let text = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:repeat\r\nDTSTART:20261216T090000Z\r\nDTEND:20261216T100000Z\r\nRRULE:FREQ=DAILY;COUNT=3\r\nEND:VEVENT\r\nBEGIN:VEVENT\r\nUID:repeat\r\nRECURRENCE-ID:20261217T090000Z\r\nDTSTART:20261217T110000Z\r\nDTEND:20261217T120000Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        _ = try ICSService.importEvents(from: text, into: db, namespace: namespace, calendarID: folder.id, replaceMissing: true)
        let all = try db.fetch(FetchDescriptor<CalendarEvent>())
        let original = try XCTUnwrap(all.first { $0.externalID == namespace + ":repeat" })
        let override = try XCTUnwrap(all.first { $0.seriesID == original.id })
        XCTAssertEqual(original.excludedDates.count, 1); XCTAssertEqual(override.calendarID, folder.id)
    }

    func testNaturalLanguageTomorrowMeeting() {
        let value = NaturalLanguageParser.parse("明天下午三点和产品经理开会，提前十五分钟提醒。", relativeTo: now, calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: value.startAt), 17); XCTAssertEqual(calendar.component(.hour, from: value.startAt), 15)
        XCTAssertEqual(value.reminderMinutes, [15]); XCTAssertEqual(value.title, "和产品经理开会"); XCTAssertFalse(value.isTask)
    }

    func testNaturalLanguageWorkdaysChineseHalfHour() {
        let value = NaturalLanguageParser.parse("每周一到周五早上八点半背单词。", relativeTo: now, calendar: calendar)
        XCTAssertEqual(value.recurrence, "workdays"); XCTAssertEqual(calendar.component(.hour, from: value.startAt), 8); XCTAssertEqual(calendar.component(.minute, from: value.startAt), 30); XCTAssertEqual(value.title, "背单词")
    }

    func testNaturalLanguageNextWednesdayTask() {
        let value = NaturalLanguageParser.parse("下周三之前完成数据库作业，优先级高。", relativeTo: now, calendar: calendar)
        XCTAssertTrue(value.isTask); XCTAssertEqual(value.priority, 2); XCTAssertEqual(calendar.component(.day, from: value.startAt), 23); XCTAssertEqual(value.title, "完成数据库作业")
    }

    func testRecurringTaskUndoDoesNotDuplicateNextInstanceAndCopiesChildren() throws {
        let db = try context()
        let task = TodoItem(title: "每日阅读", dueAt: now); task.recurrence = "daily"; task.attachmentPaths = ["/documents/book.pdf"]; db.insert(task)
        let child = TodoItem(title: "记录笔记"); child.parentID = task.id; child.attachmentPaths = ["/documents/notes.pdf"]; db.insert(child); try db.save()
        try DataStore.toggleTask(task, context: db)
        try DataStore.toggleTask(task, context: db)
        try DataStore.toggleTask(task, context: db)
        let tasks = try db.fetch(FetchDescriptor<TodoItem>())
        XCTAssertEqual(tasks.filter { $0.parentID == nil }.count, 2)
        let next = try XCTUnwrap(tasks.first { $0.parentID == nil && $0.id != task.id })
        XCTAssertEqual(tasks.filter { $0.parentID == next.id }.count, 1)
        XCTAssertEqual(next.attachmentPaths, task.attachmentPaths)
        XCTAssertEqual(tasks.first { $0.parentID == next.id }?.attachmentPaths, child.attachmentPaths)
        XCTAssertEqual(next.dueAt, calendar.date(byAdding: .day, value: 1, to: now))
    }

    func testUndoRemovesUntouchedGeneratedTaskButPreservesEditedSuccessor() throws {
        let db = try context()
        let task = TodoItem(title: "每日阅读", dueAt: now); task.recurrence = "daily"; db.insert(task); try db.save()
        try DataStore.toggleTask(task, context: db)
        try DataStore.toggleTask(task, context: db)
        XCTAssertEqual(try db.fetchCount(FetchDescriptor<TodoItem>()), 1)
        try DataStore.toggleTask(task, context: db)
        let next = try XCTUnwrap(db.fetch(FetchDescriptor<TodoItem>()).first { $0.id != task.id })
        next.title = "已编辑的下一次"; next.updatedAt = next.createdAt.addingTimeInterval(1); try db.save()
        try DataStore.toggleTask(task, context: db)
        XCTAssertEqual(try db.fetchCount(FetchDescriptor<TodoItem>()), 2)
        XCTAssertEqual(next.title, "已编辑的下一次")
    }

    func testMonthlyTaskSkipsInvalidDateAndDoesNotDrift() throws {
        let db = try context()
        // Use the device calendar here because task due dates intentionally use
        // that calendar, unlike event series which carry their own time zone.
        let cal = Calendar.current
        let start = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 1, day: 31, hour: 9)))
        let task = TodoItem(title: "月末", dueAt: start); task.recurrence = "monthly"; db.insert(task); try db.save()
        try DataStore.toggleTask(task, context: db)
        let next = try XCTUnwrap(db.fetch(FetchDescriptor<TodoItem>()).first { $0.recurrenceOriginID == task.id })
        let due = try XCTUnwrap(next.dueAt)
        XCTAssertEqual(cal.component(.month, from: due), 3); XCTAssertEqual(cal.component(.day, from: due), 31)
    }
}
