import Foundation
import SwiftData
import UserNotifications
import Combine

@MainActor final class NotificationService: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    @Published private(set) var authorization: UNAuthorizationStatus = .notDetermined
    @Published private(set) var errorMessage: String?
    private let center = UNUserNotificationCenter.current()
    private var isRescheduling = false
    private var queuedContext: ModelContext?
    private var pendingOpenInfo: [AnyHashable: Any]?
    func takePendingOpenInfo() -> [AnyHashable: Any]? { defer { pendingOpenInfo = nil }; return pendingOpenInfo }
    private var showSensitiveContent: Bool { UserDefaults.standard.bool(forKey: "showSensitiveNotifications") }
    private override init() { super.init(); center.delegate = self; configureActions(); Task { await refreshAuthorization() } }
    private func configureActions() {
        let complete = UNNotificationAction(identifier: "TASK_COMPLETE", title: "完成", options: [])
        let snooze = UNNotificationAction(identifier: "TASK_SNOOZE", title: "稍后 10 分钟", options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: "TASK", actions: [complete, snooze], intentIdentifiers: [])])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            pendingOpenInfo = info
            NotificationCenter.default.post(name: Notification.Name("ShixuOpenEntity"), object: nil, userInfo: info)
        }
        guard let idString = info["id"] as? String, let id = UUID(uuidString: idString) else { return }
        guard let container = try? AppSchema.makeContainer() else { return }
        let context = ModelContext(container)
        if response.actionIdentifier == "TASK_COMPLETE", info["entity"] as? String == "task", let task = try? context.fetch(FetchDescriptor<TodoItem>(predicate: #Predicate { $0.id == id })).first, task.deletedAt == nil, task.status != "cancelled" {
            do { if !task.isCompleted { try DataStore.toggleTask(task, context: context) }; center.removeDeliveredNotifications(withIdentifiers: [response.notification.request.identifier]); WidgetBridge.update(context: context); await reschedule(context: context) } catch { errorMessage = error.localizedDescription }
        } else if response.actionIdentifier == "TASK_SNOOZE" { await snooze(identifier: response.notification.request.identifier) }
    }
    func refreshAuthorization() async { authorization = await center.notificationSettings().authorizationStatus }
    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorization()
            return granted
        } catch { errorMessage = error.localizedDescription; await refreshAuthorization(); return false }
    }
    func reschedule(context: ModelContext) async {
        if isRescheduling { queuedContext = context; return }
        isRescheduling = true
        defer { isRescheduling = false }
        var activeContext = context
        while true {
            queuedContext = nil
            await rebuild(context: activeContext)
            guard let queued = queuedContext else { break }
            activeContext = queued
        }
    }
    private func rebuild(context: ModelContext) async {
        await refreshAuthorization()
        guard authorization == .authorized || authorization == .provisional else { return }
        let existingRequests = await center.pendingNotificationRequests()
        let scheduledIDs = existingRequests.filter { request in ["event.", "task.", "habit.", "date.", "summary."].contains { request.identifier.hasPrefix($0) } }.map(\.identifier)
        let availableSlots = max(0, 64 - (existingRequests.count - scheduledIDs.count))
        center.removePendingNotificationRequests(withIdentifiers: scheduledIDs)
        let settings = AppSettings.shared
        let cal = settings.calendar
        let now = Date()
        var pending: [(Date, UNNotificationRequest)] = []
        let eventDescriptor = FetchDescriptor<CalendarEvent>(predicate: #Predicate { $0.deletedAt == nil && $0.status == "scheduled" }, sortBy: [SortDescriptor(\.startAt)])
        let taskDescriptor = FetchDescriptor<TodoItem>(predicate: #Predicate { $0.deletedAt == nil && $0.status != "completed" && $0.status != "cancelled" })
        let habitDescriptor = FetchDescriptor<Habit>(predicate: #Predicate { !$0.isArchived && !$0.isPaused && $0.reminderEnabled })
        let dateDescriptor = FetchDescriptor<ImportantDate>()
        let events = (try? context.fetch(eventDescriptor)) ?? []
        let tasks = (try? context.fetch(taskDescriptor)) ?? []
        let habits = (try? context.fetch(habitDescriptor)) ?? []
        let habitEntries = (try? context.fetch(FetchDescriptor<HabitEntry>())) ?? []
        let special = (try? context.fetch(dateDescriptor)) ?? []
        for event in events {
            let occurrences = CalendarEngine.occurrences(events: [event], from: now, to: cal.date(byAdding: .day, value: 60, to: now) ?? now.addingTimeInterval(60 * 86400), calendar: cal)
            for occurrence in occurrences {
                for offset in Set(event.reminderMinutes).sorted() {
                    let trigger = occurrence.start.addingTimeInterval(-Double(offset * 60))
                    guard trigger > now, offset >= 0 else { continue }
                    let content = UNMutableNotificationContent()
                    let hide = !showSensitiveContent && (event.privacy == "私密" || event.privacy == "private")
                    content.title = hide || event.title.isEmpty ? "日程提醒" : event.title
                    content.body = hide ? (offset == 0 ? "日程即将开始" : "还有 \(Self.reminderLabel(offset))") : (offset == 0 ? "现在开始 · \(event.location.isEmpty ? event.category : event.location)" : "还有 \(Self.reminderLabel(offset))" + (event.location.isEmpty ? "" : " · \(event.location)"))
                    content.sound = Self.isQuiet(trigger) ? nil : .default
                    content.threadIdentifier = "calendar.\(event.calendarID?.uuidString ?? "personal")"
                    content.userInfo = ["entity": "event", "id": event.id.uuidString, "occurrence": occurrence.start.timeIntervalSince1970]
                    pending.append((trigger, UNNotificationRequest(identifier: "event.\(event.id.uuidString).\(Int(occurrence.start.timeIntervalSince1970)).\(offset)", content: content, trigger: Self.trigger(for: trigger, calendar: cal))))
                }
            }
        }
        for task in tasks {
            guard let due = task.dueAt, due > now, task.reminderMinutes >= 0 else { continue }
            let trigger = due.addingTimeInterval(-Double(task.reminderMinutes * 60))
            guard trigger > now else { continue }
            let content = UNMutableNotificationContent(); content.title = "待办提醒"; content.body = showSensitiveContent ? task.title : "有一项待办即将到期。"; content.sound = Self.isQuiet(trigger) ? nil : .default
            content.categoryIdentifier = "TASK"; content.userInfo = ["entity": "task", "id": task.id.uuidString]
            pending.append((trigger, UNNotificationRequest(identifier: "task.\(task.id.uuidString)", content: content, trigger: Self.trigger(for: trigger, calendar: cal))))
        }
        for habit in habits {
            var cursor = now
            for _ in 0..<30 {
                guard let next = Self.nextHabitReminder(habit, after: cursor, calendar: cal) else { break }
                cursor = next.addingTimeInterval(60)
                guard Self.shouldRemindHabit(habit, on: next, entries: habitEntries, now: now, calendar: cal) else { continue }
                let content = UNMutableNotificationContent(); content.title = "习惯打卡"; content.body = showSensitiveContent ? "今天记得：\(habit.title)" : "今天有一个习惯等你完成。"; content.sound = Self.isQuiet(next) ? nil : .default
                content.userInfo = ["entity": "habit", "id": habit.id.uuidString]
                pending.append((next, UNNotificationRequest(identifier: "habit.\(habit.id.uuidString).\(cal.startOfDay(for: next).timeIntervalSince1970)", content: content, trigger: Self.trigger(for: next, calendar: cal))))
            }
        }
        for item in special where item.reminderDays >= 0 {
            let target = Self.nextImportantDate(item, after: now, calendar: cal)
            let trigger = cal.date(byAdding: .day, value: -item.reminderDays, to: target).flatMap { cal.date(bySettingHour: 9, minute: 0, second: 0, of: $0) }
            guard let trigger, trigger > now else { continue }
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: trigger), to: cal.startOfDay(for: target)).day ?? 0
            let content = UNMutableNotificationContent(); content.title = item.isPrivate ? "重要日期提醒" : item.title; content.body = days == 0 ? "重要日期就在今天" : "还有 \(days) 天"; content.sound = Self.isQuiet(trigger) ? nil : .default
            content.userInfo = ["entity": "importantDate", "id": item.id.uuidString]
            pending.append((trigger, UNNotificationRequest(identifier: "date.\(item.id.uuidString).\(Int(target.timeIntervalSince1970))", content: content, trigger: Self.trigger(for: trigger, calendar: cal))))
        }
        if settings.dailySummary, let next = Self.nextDailySummary(after: now, calendar: cal) {
            let content = UNMutableNotificationContent(); content.title = "明日安排"; content.body = "打开时序 Calendar，看看明天的计划。"; content.sound = Self.isQuiet(next) ? nil : .default
            content.userInfo = ["entity": "summary"]
            var c = cal.dateComponents([.hour, .minute], from: next); c.timeZone = cal.timeZone
            pending.append((next, UNNotificationRequest(identifier: "summary.daily", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: c, repeats: true))))
        }
        // Keep the nearest 64 requests, below iOS's pending local notification limit.
        errorMessage = nil
        for (_, request) in pending.sorted(by: { $0.0 < $1.0 }).prefix(availableSlots) { do { try await center.add(request) } catch { errorMessage = error.localizedDescription } }
    }
    func scheduleTask(_ task: TodoItem) async {
        center.removePendingNotificationRequests(withIdentifiers: ["task.\(task.id.uuidString)"])
        await refreshAuthorization()
        guard authorization == .authorized || authorization == .provisional, task.deletedAt == nil, !task.isCompleted, task.status != "cancelled", task.reminderMinutes >= 0, let due = task.dueAt else { return }
        let date = due.addingTimeInterval(-Double(task.reminderMinutes * 60)); guard date > Date() else { return }
        let content = UNMutableNotificationContent(); content.title = "待办提醒"; content.body = showSensitiveContent ? task.title : "有一项待办即将到期。"; content.sound = Self.isQuiet(date) ? nil : .default; content.categoryIdentifier = "TASK"; content.userInfo = ["entity": "task", "id": task.id.uuidString]
        try? await center.add(UNNotificationRequest(identifier: "task.\(task.id.uuidString)", content: content, trigger: Self.trigger(for: date, calendar: AppSettings.shared.calendar)))
    }
    func scheduleFocus(end: Date, title: String) async {
        await refreshAuthorization(); guard authorization == .authorized || authorization == .provisional, end > Date() else { return }
        center.removePendingNotificationRequests(withIdentifiers: ["focus.timer"])
        let content = UNMutableNotificationContent(); content.title = "专注时间结束"; content.body = title.isEmpty || !showSensitiveContent ? "专注结束了，起来休息一下吧。" : "完成：\(title)。该休息一下了。"; content.sound = Self.isQuiet(end) ? nil : .default; content.userInfo = ["entity": "focus"]
        try? await center.add(UNNotificationRequest(identifier: "focus.timer", content: content, trigger: Self.trigger(for: end, calendar: AppSettings.shared.calendar)))
    }
    func cancelFocus() { center.removePendingNotificationRequests(withIdentifiers: ["focus.timer"]) }
    func snooze(identifier: String, minutes: Int = 10) async {
        let delivered = await center.deliveredNotifications().first { $0.request.identifier == identifier }
        guard let delivered else { return }
        let content = delivered.request.content.mutableCopy() as? UNMutableNotificationContent ?? UNMutableNotificationContent()
        content.title = "稍后提醒"
        try? await center.add(UNNotificationRequest(identifier: "snooze.\(UUID().uuidString)", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(max(1, minutes) * 60), repeats: false)))
    }
    func remove(identifier: String) async { center.removePendingNotificationRequests(withIdentifiers: [identifier]); center.removeDeliveredNotifications(withIdentifiers: [identifier]) }
    static func trigger(for date: Date, calendar: Calendar) -> UNCalendarNotificationTrigger { var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date); components.timeZone = calendar.timeZone; return UNCalendarNotificationTrigger(dateMatching: components, repeats: false) }
    static func reminderLabel(_ minutes: Int) -> String { minutes <= 0 ? "0 分钟" : minutes < 60 ? "\(minutes) 分钟" : minutes % 60 == 0 ? "\(minutes / 60) 小时" : "\(minutes / 60) 小时 \(minutes % 60) 分钟" }
    static func nextDailySummary(after now: Date, calendar: Calendar) -> Date? { calendar.nextDate(after: now, matching: DateComponents(hour: 21, minute: 0), matchingPolicy: .nextTime) }
    static func isQuiet(_ date: Date) -> Bool {
        let settings = AppSettings.shared; guard settings.quietHours else { return false }
        let hour = settings.calendar.component(.hour, from: date)
        if settings.quietStart == settings.quietEnd { return true }
        return settings.quietStart < settings.quietEnd ? (hour >= settings.quietStart && hour < settings.quietEnd) : (hour >= settings.quietStart || hour < settings.quietEnd)
    }
    static func nextImportantDate(_ date: ImportantDate, after now: Date, calendar: Calendar) -> Date {
        ImportantDateMath.nextDate(for: date.date, yearly: date.repeatsYearly, now: now, calendar: calendar)
    }
    private static func nextHabitReminder(_ habit: Habit, after now: Date, calendar: Calendar) -> Date? {
        for day in 0...7 {
            guard let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)), let timed = calendar.date(bySettingHour: habit.reminderHour, minute: habit.reminderMinute, second: 0, of: date), timed > now else { continue }
            let weekday = calendar.component(.weekday, from: date)
            if habit.weekdays.contains(weekday) { return timed }
        }
        return nil
    }
    static func shouldRemindHabit(_ habit: Habit, on date: Date, entries: [HabitEntry], now: Date, calendar: Calendar) -> Bool {
        guard !habit.isPaused, !habit.isArchived, habit.reminderEnabled, habit.weekdays.contains(calendar.component(.weekday, from: date)) else { return false }
        if habit.frequency == "weekly" {
            let interval = HabitMath.weekInterval(containing: date, calendar: calendar)
            guard !HabitMath.weekHasPause(habit, interval: interval, calendar: calendar) else { return false }
            return HabitMath.weeklyValue(habit, on: date, entries: entries, now: now, calendar: calendar) < Double(max(1, habit.weeklyTarget))
        }
        return HabitMath.isDue(habit, on: date, calendar: calendar) && HabitMath.value(for: habit.id, on: date, entries: entries, calendar: calendar) < habit.targetValue
    }
}
