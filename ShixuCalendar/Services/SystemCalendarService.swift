import EventKit
import Foundation
import SwiftData

@MainActor final class SystemCalendarService {
    static let shared = SystemCalendarService()
    private let store = EKEventStore()
    func requestAccess() async throws -> Bool { try await store.requestFullAccessToEvents() }
    func availableCalendars() -> [EKCalendar] { store.calendars(for: .event) }
    func importCalendar(_ calendar: EKCalendar, from: Date, to: Date, into context: ModelContext) throws -> Int {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw SystemCalendarError.permission }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: [calendar])
        let existing = try context.fetch(FetchDescriptor<CalendarEvent>())
        var count = 0
        for source in store.events(matching: predicate) {
            let externalID = "eventkit:\(source.eventIdentifier ?? source.calendarItemIdentifier):\(source.startDate.timeIntervalSince1970)"
            if existing.contains(where: { $0.externalID == externalID }) { continue }
            let event = CalendarEvent(title: source.title ?? "未命名日程", startAt: source.startDate, endAt: source.endDate)
            event.externalID = externalID; event.notes = source.notes ?? ""; event.location = source.location ?? ""; event.isAllDay = source.isAllDay; event.timeZoneID = source.timeZone?.identifier ?? TimeZone.current.identifier
            event.reminderMinutes = source.alarms?.map { alarm in max(0, Int((alarm.absoluteDate.map { source.startDate.timeIntervalSince($0) } ?? -alarm.relativeOffset) / 60)) } ?? []
            context.insert(event); count += 1
        }
        try context.save(); return count
    }
    func exportEvent(_ event: CalendarEvent, to calendar: EKCalendar? = nil) throws {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw SystemCalendarError.permission }
        guard let target = calendar ?? store.defaultCalendarForNewEvents, target.allowsContentModifications else { throw SystemCalendarError.readOnly }
        let item = EKEvent(eventStore: store); item.calendar = target; item.title = event.title; item.startDate = event.startAt; item.endDate = event.endAt; item.isAllDay = event.isAllDay; item.notes = event.notes; item.location = event.location; item.timeZone = TimeZone(identifier: event.timeZoneID)
        item.alarms = event.reminderMinutes.filter { $0 >= 0 }.map { EKAlarm(relativeOffset: -Double($0 * 60)) }
        item.availability = event.availability == "空闲" ? .free : .busy
        let frequency: EKRecurrenceFrequency?
        switch event.recurrence { case "daily", "workdays": frequency = .daily; case "weekly": frequency = .weekly; case "monthly": frequency = .monthly; case "yearly": frequency = .yearly; default: frequency = nil }
        if let frequency {
            var ruleCalendar = Calendar(identifier: .gregorian); ruleCalendar.timeZone = TimeZone(identifier: event.timeZoneID) ?? .current
            var weekdays = event.recurrence == "workdays" ? [2,3,4,5,6] : event.recurrenceWeekdays
            if event.recurrence == "monthly", event.recurrenceMonthOrdinal != 0, weekdays.isEmpty { weekdays = [ruleCalendar.component(.weekday, from: event.startAt)] }
            let days = weekdays.compactMap { EKWeekday(rawValue: $0) }.map { weekday in
                event.recurrence == "monthly" && event.recurrenceMonthOrdinal != 0 ? EKRecurrenceDayOfWeek(weekday, weekNumber: event.recurrenceMonthOrdinal) : EKRecurrenceDayOfWeek(weekday)
            }
            let end = event.recurrenceEnd.map { EKRecurrenceEnd(end: $0) } ?? (event.recurrenceCount > 0 ? EKRecurrenceEnd(occurrenceCount: event.recurrenceCount) : nil)
            item.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: frequency, interval: max(1, event.recurrenceInterval), daysOfTheWeek: days.isEmpty ? nil : days, daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: end))
        }
        try store.save(item, span: .thisEvent, commit: true)
        if frequency != nil, !event.excludedDates.isEmpty {
            var ruleCalendar = Calendar(identifier: .gregorian); ruleCalendar.timeZone = TimeZone(identifier: event.timeZoneID) ?? .current
            let seriesIdentifier = item.calendarItemIdentifier
            var exceptions: [EKEvent] = []
            for date in event.excludedDates {
                let day = ruleCalendar.startOfDay(for: date)
                let end = ruleCalendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
                let predicate = store.predicateForEvents(withStart: day, end: end, calendars: [target])
                exceptions += store.events(matching: predicate).filter { $0.calendarItemIdentifier == seriesIdentifier && ruleCalendar.isDate($0.startDate, inSameDayAs: date) }
            }
            for exception in exceptions { try store.remove(exception, span: .thisEvent, commit: false) }
            try store.commit()
        }
    }
    enum SystemCalendarError: LocalizedError {
        case permission, readOnly
        var errorDescription: String? { self == .permission ? "需要系统日历完整访问权限" : "该系统日历为只读，请选择可编辑的日历" }
    }
}
