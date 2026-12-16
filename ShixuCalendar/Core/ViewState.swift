import SwiftUI

enum MainTab: Hashable { case calendar, tasks, views, profile }
enum ProfileDestination: String, Identifiable, Hashable {
    case focus, habits, goals, statistics, importantDates, theme, calendars, data, sharing, settings
    var id: String { rawValue }
}
enum CalendarViewMode: String, CaseIterable, Identifiable {
    case day = "日", week = "周", multiDay = "多日", month = "月", year = "年", agenda = "日程", timeline = "时间线"
    var id: String { rawValue }
}

@MainActor @Observable final class CalendarNavigation {
    var tab: MainTab = .calendar
    var profileDestination: ProfileDestination?
    var showCreateMenu = false
    var pendingDueDate: Date?
    var quickTaskPriority = 1
    var fetchError: String?
    var selectedDate = AppSettings.shared.calendar.startOfDay(for: .now)
    var mode: CalendarViewMode = .month
    var visibleDayCount = 3
    var showWeekends = true
    var showCompleted = false
    var monthOffset = 0
    var searchText = ""
    var selectedCalendarID: UUID?
    var selectedCategory = "全部"
    var pendingTask: TodoItem?
    var alert: String?
    var presentation: SheetDestination?
    func changeDate(by component: Calendar.Component, amount: Int) {
        selectedDate = AppSettings.shared.calendar.date(byAdding: component, value: amount, to: selectedDate) ?? selectedDate
    }
}

enum SheetDestination: Identifiable {
    case event(CalendarEvent?, Date), eventRange(Date, Date), task(TodoItem?), search, notifications, calendars, focus, settings, detail(CalendarEvent, Date? = nil), importICS, openICS(URL)
    var id: String {
        switch self {
        case .event(let event, let date): return "event-\(event?.id.uuidString ?? date.ISO8601Format())"
        case .eventRange(let start, let end): return "range-\(start.timeIntervalSince1970)-\(end.timeIntervalSince1970)"
        case .task(let task): return "task-\(task?.id.uuidString ?? "new")"
        case .search: return "search"
        case .notifications: return "notifications"
        case .calendars: return "calendars"
        case .focus: return "focus"
        case .settings: return "settings"
        case .detail(let event, let date): return "detail-\(event.id.uuidString)-\(date?.timeIntervalSince1970 ?? 0)"
        case .importICS: return "importics"
        case .openICS(let url): return "openics-\(url.absoluteString)"
        }
    }
}
