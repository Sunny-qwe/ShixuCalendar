import Foundation
import SwiftData

@Model final class CalendarFolder {
    var id: UUID = UUID()
    var name: String = "个人生活"
    var colorHex: String = "55CBB3"
    var symbol: String = "person"
    var isVisible: Bool = true
    var isDefault: Bool = false
    var privacy: String = "private"
    var defaultReminder: Int = 15
    var subscriptionURL: String = ""
    var lastSubscriptionSync: Date? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    init(name: String, colorHex: String, symbol: String = "calendar", isDefault: Bool = false) {
        self.name = name; self.colorHex = colorHex; self.symbol = symbol; self.isDefault = isDefault
    }
}

@Model final class CalendarEvent {
    var id: UUID = UUID()
    var calendarID: UUID?
    var title: String = ""
    var notes: String = ""
    var startAt: Date = Date()
    var endAt: Date = Date()
    var isAllDay: Bool = false
    var timeZoneID: String = TimeZone.current.identifier
    var location: String = ""
    var category: String = "生活"
    var colorHex: String = "3978FF"
    var symbol: String = "calendar"
    var recurrence: String = "none"
    var recurrenceInterval: Int = 1
    var recurrenceWeekdays: [Int] = []
    var recurrenceMonthOrdinal: Int = 0
    var recurrenceEnd: Date?
    var recurrenceCount: Int = 0
    var excludedDates: [Date] = []
    var reminderMinutes: [Int] = [15]
    var participants: String = ""
    var tags: String = ""
    var attachmentPaths: [String] = []
    var availability: String = "忙碌"
    var privacy: String = "私密"
    var status: String = "scheduled"
    var linkedTaskID: UUID?
    var linkedHabitID: UUID?
    var seriesID: UUID?
    var externalID: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?
    init(title: String, startAt: Date, endAt: Date, colorHex: String = "3978FF", calendarID: UUID? = nil) {
        self.title = title; self.startAt = startAt; self.endAt = endAt; self.colorHex = colorHex; self.calendarID = calendarID
    }
}

@Model final class TaskList {
    var id: UUID = UUID()
    var name: String = "收件箱"
    var colorHex: String = "3978FF"
    var sortOrder: Int = 0
    var isArchived: Bool = false
    var createdAt: Date = Date()
    init(name: String, colorHex: String = "3978FF") { self.name = name; self.colorHex = colorHex }
}

@Model final class TodoItem {
    var id: UUID = UUID()
    var listID: UUID?
    var parentID: UUID?
    var goalID: UUID?
    var title: String = ""
    var notes: String = ""
    var attachmentPaths: [String] = []
    var dueAt: Date?
    var priority: Int = 1
    var status: String = "pending"
    var tags: String = ""
    var estimatedMinutes: Int = 25
    var actualMinutes: Int = 0
    var reminderMinutes: Int = 15
    var recurrence: String = "none"
    var sortOrder: Int = 0
    var recurrenceOriginID: UUID?
    var completedAt: Date?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var deletedAt: Date?
    init(title: String, dueAt: Date? = nil, priority: Int = 1, listID: UUID? = nil) {
        self.title = title; self.dueAt = dueAt; self.priority = priority; self.listID = listID
    }
    var isCompleted: Bool { status == "completed" }
}

@Model final class Habit {
    var id: UUID = UUID()
    var title: String = ""
    var symbol: String = "drop.fill"
    var colorHex: String = "55CBB3"
    var weekdays: [Int] = [1,2,3,4,5,6,7]
    var targetValue: Double = 1
    var frequency: String = "daily"
    var weeklyTarget: Int = 3
    var unit: String = "次"
    var reminderHour: Int = 20
    var reminderMinute: Int = 0
    var reminderEnabled: Bool = false
    var isPaused: Bool = false
    var pausedIntervals: [Date] = []
    var pausedAt: Date?
    var isArchived: Bool = false
    var createdAt: Date = Date()
    init(title: String, symbol: String = "drop.fill", colorHex: String = "55CBB3", targetValue: Double = 1, unit: String = "次") {
        self.title = title; self.symbol = symbol; self.colorHex = colorHex; self.targetValue = targetValue; self.unit = unit
    }
}

@Model final class HabitEntry {
    var id: UUID = UUID()
    var habitID: UUID = UUID()
    var date: Date = Date()
    var value: Double = 0
    var note: String = ""
    init(habitID: UUID, date: Date = Date(), value: Double) { self.habitID = habitID; self.date = date; self.value = value }
}

@Model final class Goal {
    var id: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var attachmentPaths: [String] = []
    var colorHex: String = "A58BFF"
    var startAt: Date = Date()
    var dueAt: Date = Date()
    var progress: Double = 0
    var status: String = "active"
    var isProject: Bool = false
    var owner: String = "我"
    var review: String = ""
    var createdAt: Date = Date()
    init(title: String, dueAt: Date, colorHex: String = "A58BFF") { self.title = title; self.dueAt = dueAt; self.colorHex = colorHex }
}

@Model final class Milestone {
    var id: UUID = UUID()
    var goalID: UUID = UUID()
    var title: String = ""
    var dueAt: Date = Date()
    var isCompleted: Bool = false
    init(goalID: UUID, title: String, dueAt: Date) { self.goalID = goalID; self.title = title; self.dueAt = dueAt }
}

@Model final class FocusSession {
    var id: UUID = UUID()
    var taskID: UUID?
    var startAt: Date = Date()
    var endAt: Date = Date()
    var durationMinutes: Double = 0
    var kind: String = "focus"
    init(startAt: Date, endAt: Date, taskID: UUID? = nil, kind: String = "focus") {
        self.startAt = startAt; self.endAt = endAt; self.taskID = taskID; self.kind = kind; self.durationMinutes = max(0, endAt.timeIntervalSince(startAt) / 60)
    }
}

@Model final class ImportantDate {
    var id: UUID = UUID()
    var title: String = ""
    var date: Date = Date()
    var symbol: String = "gift.fill"
    var colorHex: String = "FF9DB7"
    var repeatsYearly: Bool = true
    var isLunar: Bool = false
    var reminderDays: Int = 1
    var isPrivate: Bool = false
    init(title: String, date: Date, symbol: String = "gift.fill", repeatsYearly: Bool = true) {
        self.title = title; self.date = date; self.symbol = symbol; self.repeatsYearly = repeatsYearly
    }
}

@Model final class AppNotice {
    var id: UUID = UUID()
    var title: String = ""
    var body: String = ""
    var date: Date = Date()
    var isRead: Bool = false
    var relatedID: UUID?
    var kind: String = "event"
    init(title: String, body: String, date: Date = Date(), relatedID: UUID? = nil, kind: String = "event") {
        self.title = title; self.body = body; self.date = date; self.relatedID = relatedID; self.kind = kind
    }
}

enum AppSchema {
    static var schema: Schema { Schema([CalendarFolder.self, CalendarEvent.self, TaskList.self, TodoItem.self, Habit.self, HabitEntry.self, Goal.self, Milestone.self, FocusSession.self, ImportantDate.self, AppNotice.self]) }
    @MainActor static func makeContainer() throws -> ModelContainer {
        let configuration = ModelConfiguration("ShixuCalendar", schema: schema, cloudKitDatabase: BuildCapabilities.cloudKit && AppSettings.shared.cloudEnabled ? .private("iCloud.com.shixu.calendar") : .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }
}
