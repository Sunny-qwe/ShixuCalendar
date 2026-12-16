import Foundation
import SwiftData

@MainActor enum DataStore {
    static func save(context: ModelContext) throws {
        do { try context.save() }
        catch { context.rollback(); throw error }
    }

    /// Samples are dated relative to the first launch, never presented as live data.
    /// The persistent flag prevents re-seeding after users delete their samples.
    static func seedIfNeeded(context: ModelContext) throws {
        let key = "shixu.seed.v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let existing = try context.fetchCount(FetchDescriptor<CalendarFolder>())
        guard existing == 0 else { UserDefaults.standard.set(true, forKey: key); return }
        let work = CalendarFolder(name: "工作安排", colorHex: "3978FF", symbol: "briefcase")
        let personal = CalendarFolder(name: "个人生活", colorHex: "55CBB3", symbol: "leaf", isDefault: true)
        let study = CalendarFolder(name: "学习计划", colorHex: "A58BFF", symbol: "book")
        let family = CalendarFolder(name: "家庭事务", colorHex: "FFB547", symbol: "house")
        [work, personal, study, family, CalendarFolder(name: "健康运动", colorHex: "55CBB3", symbol: "dumbbell"), CalendarFolder(name: "生日纪念日", colorHex: "FF9DB7", symbol: "gift"), CalendarFolder(name: "旅行出行", colorHex: "A7ABC6", symbol: "airplane")].forEach(context.insert)
        let cal = AppSettings.shared.calendar
        let today = cal.startOfDay(for: Date())
        func at(_ hour: Int, _ minute: Int = 0, day: Int = 0) -> Date {
            let date = cal.date(byAdding: .day, value: day, to: today) ?? today
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
        }
        let meeting = CalendarEvent(title: "项目需求评审会议", startAt: at(9), endAt: at(10), calendarID: work.id)
        meeting.location = "会议室 A301"; meeting.category = "会议"; meeting.symbol = "video"; meeting.notes = "示例日程：讨论产品需求与下一阶段计划。可编辑或删除。"
        let gym = CalendarEvent(title: "健身房运动", startAt: at(14), endAt: at(15, 30), colorHex: "55CBB3", calendarID: personal.id)
        gym.location = "健身房"; gym.category = "运动"; gym.symbol = "dumbbell"
        let dinner = CalendarEvent(title: "和朋友聚餐", startAt: at(19, 30), endAt: at(21), colorHex: "A58BFF", calendarID: personal.id)
        dinner.location = "火锅店"; dinner.category = "生活"; dinner.symbol = "fork.knife"
        let learning = CalendarEvent(title: "学习", startAt: at(16, day: 1), endAt: at(17, day: 1), colorHex: "A58BFF", calendarID: study.id)
        learning.symbol = "book"; learning.category = "学习"
        [meeting, gym, dinner, learning].forEach(context.insert)
        let inbox = TaskList(name: "收件箱"); context.insert(inbox)
        for (index, title) in ["完成周报", "购买生活用品", "学习 SwiftUI"].enumerated() {
            let task = TodoItem(title: title, dueAt: at(18), priority: index == 0 ? 2 : 1, listID: inbox.id)
            task.sortOrder = index; context.insert(task)
        }
        context.insert(Habit(title: "每天喝水", targetValue: 8, unit: "杯"))
        context.insert(Habit(title: "阅读 20 分钟", symbol: "book.fill", colorHex: "A58BFF", targetValue: 20, unit: "分钟"))
        let goal = Goal(title: "养成更有条理的生活", dueAt: cal.date(byAdding: .month, value: 1, to: today) ?? today)
        context.insert(goal)
        context.insert(Milestone(goalID: goal.id, title: "记录本周的重要计划", dueAt: cal.date(byAdding: .day, value: 7, to: today) ?? today))
        context.insert(ImportantDate(title: "我的生日", date: cal.date(byAdding: .day, value: 32, to: today) ?? today))
        try save(context: context)
        UserDefaults.standard.set(true, forKey: key)
    }

    static func softDelete(event: CalendarEvent, context: ModelContext) throws {
        event.deletedAt = Date(); event.updatedAt = Date()
        try save(context: context)
    }

    @discardableResult static func duplicate(event: CalendarEvent, on date: Date, context: ModelContext) -> CalendarEvent {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: event.timeZoneID) ?? .current
        let clock = calendar.dateComponents([.hour, .minute, .second], from: event.startAt)
        let start = event.isAllDay ? calendar.startOfDay(for: date) : calendar.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: clock.second ?? 0, of: date) ?? date
        let copy = CalendarEvent(title: event.title, startAt: start, endAt: CalendarEngine.occurrenceEnd(event: event, start: start, calendar: calendar), colorHex: event.colorHex, calendarID: event.calendarID)
        copy.notes = event.notes; copy.isAllDay = event.isAllDay; copy.timeZoneID = event.timeZoneID; copy.location = event.location; copy.category = event.category; copy.symbol = event.symbol; copy.reminderMinutes = event.reminderMinutes; copy.participants = event.participants; copy.tags = event.tags; copy.attachmentPaths = event.attachmentPaths; copy.availability = event.availability; copy.privacy = event.privacy; copy.linkedHabitID = event.linkedHabitID
        context.insert(copy)
        return copy
    }

    static func toggleTask(_ task: TodoItem, context: ModelContext) throws {
        let all = try context.fetch(FetchDescriptor<TodoItem>())
        let wasCompleted = task.isCompleted
        task.status = wasCompleted ? "pending" : "completed"
        task.completedAt = wasCompleted ? nil : Date()
        task.updatedAt = Date()
        if wasCompleted {
            // Undo also withdraws the generated successor, provided nobody has
            // edited or started it. Edited/completed successors remain intact.
            for next in all where next.recurrenceOriginID == task.id && next.deletedAt == nil {
                let children = all.filter { $0.parentID == next.id && $0.deletedAt == nil }
                let untouched = next.status == "pending" && next.actualMinutes == 0 && next.updatedAt == next.createdAt && children.allSatisfy { $0.status == "pending" && $0.actualMinutes == 0 && $0.updatedAt == $0.createdAt }
                if untouched { children.forEach(context.delete); context.delete(next) }
            }
        }
        // A completed recurring task stays in history; the next instance is a new
        // record. A dedicated provenance ID prevents duplicate instances.
        if !wasCompleted && task.recurrence != "none" {
            let existing = all.first { $0.recurrenceOriginID == task.id && $0.deletedAt == nil }
            if existing == nil {
                let base = task.dueAt ?? Date()
                let cal = AppSettings.shared.calendar
                let nextDate: Date?
                switch task.recurrence {
                case "daily": nextDate = cal.date(byAdding: .day, value: 1, to: base)
                case "workdays":
                    var date = cal.date(byAdding: .day, value: 1, to: base) ?? base
                    while cal.isDateInWeekend(date) { date = cal.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86400) }
                    nextDate = date
                case "weekly": nextDate = cal.date(byAdding: .day, value: 7, to: base)
                case "monthly": nextDate = nextMatchingDate(after: base, component: .month, calendar: cal)
                case "yearly": nextDate = nextMatchingDate(after: base, component: .year, calendar: cal)
                default: nextDate = nil
                }
                if let nextDate {
                    let next = TodoItem(title: task.title, dueAt: nextDate, priority: task.priority, listID: task.listID)
                    next.notes = task.notes; next.goalID = task.goalID; next.tags = task.tags; next.attachmentPaths = task.attachmentPaths; next.estimatedMinutes = task.estimatedMinutes; next.reminderMinutes = task.reminderMinutes; next.recurrence = task.recurrence; next.sortOrder = task.sortOrder; next.recurrenceOriginID = task.id; next.updatedAt = next.createdAt
                    context.insert(next)
                    for child in all.filter({ $0.parentID == task.id && $0.deletedAt == nil }) {
                        let copy = TodoItem(title: child.title, priority: child.priority, listID: child.listID)
                        copy.parentID = next.id; copy.notes = child.notes; copy.attachmentPaths = child.attachmentPaths; copy.estimatedMinutes = child.estimatedMinutes; copy.sortOrder = child.sortOrder; copy.updatedAt = copy.createdAt
                        context.insert(copy)
                    }
                }
            }
        }
        try save(context: context)
    }

    private static func nextMatchingDate(after base: Date, component: Calendar.Component, calendar: Calendar) -> Date? {
        let original = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: base)
        guard let periodStart = calendar.dateInterval(of: component, for: base)?.start else { return nil }
        for offset in 1...12 {
            guard let period = calendar.date(byAdding: component, value: offset, to: periodStart) else { continue }
            var parts = calendar.dateComponents([.year, .month], from: period)
            if component == .year { parts.month = original.month }
            parts.day = original.day; parts.hour = original.hour; parts.minute = original.minute; parts.second = original.second
            guard let candidate = calendar.date(from: parts) else { continue }
            let check = calendar.dateComponents([.month, .day], from: candidate)
            if check.day == original.day && (component != .year || check.month == original.month) { return candidate }
        }
        return nil
    }
}
