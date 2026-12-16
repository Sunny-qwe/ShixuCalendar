import Foundation
import SwiftData
import WidgetKit

enum WidgetBridge {
    static let appGroup = "group.com.shixu.calendar"
    static let suite = BuildCapabilities.widgets ? UserDefaults(suiteName: appGroup) : nil
    @MainActor static func update(context: ModelContext) {
        guard BuildCapabilities.widgets else { return }
        let calendar = AppSettings.shared.calendar
        let now = Date(); let start = calendar.startOfDay(for: now)
        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: start) else { return }
        let descriptor = FetchDescriptor<CalendarEvent>(predicate: #Predicate { $0.deletedAt == nil && $0.status == "scheduled" }, sortBy: [SortDescriptor(\.startAt)])
        let events = (try? context.fetch(descriptor)) ?? []
        let visibleCalendars = (try? context.fetch(FetchDescriptor<CalendarFolder>(predicate: #Predicate { $0.isVisible }))) ?? []
        let ids = Set(visibleCalendars.map(\.id))
        let visibleEvents = events.filter { $0.calendarID == nil || ids.contains($0.calendarID!) }
        let rangeEnd = calendar.date(byAdding: .day, value: 8, to: start) ?? nextDay
        let upcoming = CalendarEngine.occurrences(events: visibleEvents, from: start, to: rangeEnd, calendar: calendar)
        let today = upcoming.filter { $0.start < nextDay && $0.end > start }
        let widgets = today.prefix(3).map { occurrence in
            WidgetEvent(id: occurrence.id, title: UserDefaults.standard.bool(forKey: "showSensitiveNotifications") || (occurrence.event.privacy != "私密" && occurrence.event.privacy != "private") ? occurrence.event.title : "已安排日程", startAt: occurrence.start, endAt: occurrence.end, colorHex: occurrence.event.colorHex)
        }
        let dates = (try? context.fetch(FetchDescriptor<ImportantDate>())) ?? []
        let future = dates.map { item -> (ImportantDate, Date) in (item, NotificationService.nextImportantDate(item, after: now, calendar: calendar)) }.filter { $0.1 >= start }.min { $0.1 < $1.1 }
        let components = calendar.dateComponents([.weekday, .day], from: now)
        let weekday = calendar.weekdaySymbols[(max(1, (components.weekday ?? 1)) - 1) % 7]
        let showSensitive = UserDefaults.standard.bool(forKey: "showSensitiveNotifications")
        let snapshot = WidgetSnapshot(updatedAt: now, date: now, weekday: weekday, dayNumber: components.day ?? 1, todayEvents: widgets, scheduledEvents: upcoming.map { occurrence in let event = occurrence.event; let title = showSensitive || (event.privacy != "私密" && event.privacy != "private") ? event.title : "已安排日程"; return WidgetEvent(id: occurrence.id, title: title, startAt: occurrence.start, endAt: occurrence.end, colorHex: event.colorHex) }, todayCount: today.count, timeZoneID: calendar.timeZone.identifier, use24Hour: AppSettings.shared.use24Hour, showSensitiveContent: showSensitive, nextSpecialTitle: future.map { $0.0.isPrivate && !showSensitive ? "重要日子" : $0.0.title }, nextSpecialDate: future?.1, nextSpecialDays: future.map { max(0, calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: $0.1)).day ?? 0) })
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        suite?.set(data, forKey: "todaySnapshot"); WidgetCenter.shared.reloadAllTimelines()
    }
}
