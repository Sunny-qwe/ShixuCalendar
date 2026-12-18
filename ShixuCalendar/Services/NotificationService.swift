import Foundation
import SwiftData
import UserNotifications
import Combine

struct HolidayReminderSchedule: Equatable {
    let identifier: String
    let triggerDate: Date
    let holidayDate: Date
    let names: [String]
    let daysBefore: Int

    var title: String {
        let joined = names.joined(separator: "、")
        return daysBefore == 0 ? "今天是\(joined)" : "明天是\(joined)"
    }

    var body: String {
        let joined = names.joined(separator: "、")
        if daysBefore == 0 {
            return names.count == 1 ? "祝你\(joined)快乐！打开时序 Calendar 查看今日安排。" : "今日节日：\(joined)，祝你节日快乐！"
        }
        return "提前提醒：明天就是\(joined)，记得提前做好安排。"
    }
}

@MainActor final class NotificationService: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    @Published private(set) var authorization: UNAuthorizationStatus = .notDetermined
    @Published private(set) var scheduledCount: Int = 0
    @Published private(set) var errorMessage: String?
    private let center = UNUserNotificationCenter.current()
    private var isRescheduling = false
    private var queuedContext: ModelContext?
    private var queuedPermissionRequest = false
    private var pendingOpenInfo: [AnyHashable: Any]?
    private static let managedPrefixes = ["event.", "task.", "habit.", "date.", "summary.", "briefing.", "holiday.", "goal.", "milestone.", "overdue."]

    func takePendingOpenInfo() -> [AnyHashable: Any]? { defer { pendingOpenInfo = nil }; return pendingOpenInfo }
    private var showSensitiveContent: Bool { UserDefaults.standard.bool(forKey: "showSensitiveNotifications") }

    private override init() {
        super.init()
        center.delegate = self
        configureActions()
        Task { await refreshAuthorization() }
    }

    private func configureActions() {
        let completeTask = UNNotificationAction(identifier: "TASK_COMPLETE", title: "完成", options: [])
        let snoozeTask = UNNotificationAction(identifier: "TASK_SNOOZE", title: "稍后 10 分钟", options: [])
        let snoozeEvent = UNNotificationAction(identifier: "EVENT_SNOOZE", title: "稍后 10 分钟", options: [])
        let completeHabit = UNNotificationAction(identifier: "HABIT_COMPLETE", title: "今日打卡", options: [])
        let snoozeHabit = UNNotificationAction(identifier: "HABIT_SNOOZE", title: "稍后 10 分钟", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "TASK", actions: [completeTask, snoozeTask], intentIdentifiers: []),
            UNNotificationCategory(identifier: "EVENT", actions: [snoozeEvent], intentIdentifiers: []),
            UNNotificationCategory(identifier: "HABIT", actions: [completeHabit, snoozeHabit], intentIdentifiers: [])
        ])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            pendingOpenInfo = info
            NotificationCenter.default.post(name: Notification.Name("ShixuOpenEntity"), object: nil, userInfo: info)
        }
        if response.actionIdentifier == "TASK_SNOOZE" || response.actionIdentifier == "EVENT_SNOOZE" || response.actionIdentifier == "HABIT_SNOOZE" {
            await snooze(identifier: response.notification.request.identifier)
            return
        }
        guard let idString = info["id"] as? String, let id = UUID(uuidString: idString) else { return }
        guard let container = try? AppSchema.makeContainer() else { return }
        let context = ModelContext(container)
        if response.actionIdentifier == "TASK_COMPLETE", info["entity"] as? String == "task",
           let task = try? context.fetch(FetchDescriptor<TodoItem>(predicate: #Predicate { $0.id == id })).first,
           task.deletedAt == nil, task.status != "cancelled" {
            do {
                if !task.isCompleted { try DataStore.toggleTask(task, context: context) }
                center.removeDeliveredNotifications(withIdentifiers: [response.notification.request.identifier])
                WidgetBridge.update(context: context)
                await reschedule(context: context)
            } catch { errorMessage = error.localizedDescription }
        } else if response.actionIdentifier == "HABIT_COMPLETE", info["entity"] as? String == "habit",
                  let habit = try? context.fetch(FetchDescriptor<Habit>(predicate: #Predicate { $0.id == id })).first,
                  !habit.isArchived, !habit.isPaused {
            do {
                let cal = AppSettings.shared.calendar
                let entries = (try? context.fetch(FetchDescriptor<HabitEntry>())) ?? []
                if habit.frequency == "weekly" {
                    context.insert(HabitEntry(habitID: habit.id, date: Date(), value: 1))
                } else {
                    let current = HabitMath.value(for: habit.id, on: Date(), entries: entries, calendar: cal)
                    if current < habit.targetValue {
                        context.insert(HabitEntry(habitID: habit.id, date: Date(), value: max(1, habit.targetValue - current)))
                    }
                }
                try DataStore.save(context: context)
                center.removeDeliveredNotifications(withIdentifiers: [response.notification.request.identifier])
                WidgetBridge.update(context: context)
                await reschedule(context: context)
            } catch { errorMessage = error.localizedDescription }
        }
    }

    func refreshAuthorization() async {
        authorization = await center.notificationSettings().authorizationStatus
        scheduledCount = await center.pendingNotificationRequests().count
    }

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorization()
            return granted
        } catch {
            errorMessage = error.localizedDescription
            await refreshAuthorization()
            return false
        }
    }

    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        await refreshAuthorization()
        if authorization == .authorized || authorization == .provisional { return true }
        if authorization == .notDetermined { return await requestAuthorization() }
        return false
    }

    func reschedule(context: ModelContext, requestPermissionIfNeeded: Bool = false) async {
        if isRescheduling {
            queuedContext = context
            queuedPermissionRequest = queuedPermissionRequest || requestPermissionIfNeeded
            return
        }
        isRescheduling = true
        defer { isRescheduling = false }
        var activeContext = context
        var shouldRequest = requestPermissionIfNeeded
        while true {
            queuedContext = nil
            queuedPermissionRequest = false
            await rebuild(context: activeContext, requestPermissionIfNeeded: shouldRequest)
            guard let queued = queuedContext else { break }
            activeContext = queued
            shouldRequest = queuedPermissionRequest
        }
    }

    private func rebuild(context: ModelContext, requestPermissionIfNeeded: Bool) async {
        if requestPermissionIfNeeded {
            _ = await requestAuthorizationIfNeeded()
        } else {
            await refreshAuthorization()
        }
        guard authorization == .authorized || authorization == .provisional else {
            scheduledCount = 0
            return
        }
        let existingRequests = await center.pendingNotificationRequests()
        let scheduledIDs = existingRequests.filter { request in
            Self.managedPrefixes.contains { request.identifier.hasPrefix($0) }
        }.map(\.identifier)
        let preservedCount = existingRequests.count - scheduledIDs.count
        let availableSlots = max(0, 64 - preservedCount)
        center.removePendingNotificationRequests(withIdentifiers: scheduledIDs)

        let settings = AppSettings.shared
        let cal = settings.calendar
        let now = Date()
        var pending: [(Date, UNNotificationRequest)] = []

        let eventDescriptor = FetchDescriptor<CalendarEvent>(predicate: #Predicate { $0.deletedAt == nil && $0.status == "scheduled" }, sortBy: [SortDescriptor(\.startAt)])
        let taskDescriptor = FetchDescriptor<TodoItem>(predicate: #Predicate { $0.deletedAt == nil && $0.status != "completed" && $0.status != "cancelled" })
        let habitDescriptor = FetchDescriptor<Habit>(predicate: #Predicate { !$0.isArchived && !$0.isPaused && $0.reminderEnabled })
        let dateDescriptor = FetchDescriptor<ImportantDate>()
        let goalDescriptor = FetchDescriptor<Goal>(predicate: #Predicate { $0.status == "active" })
        let milestoneDescriptor = FetchDescriptor<Milestone>(predicate: #Predicate { !$0.isCompleted })

        let events = (try? context.fetch(eventDescriptor)) ?? []
        let tasks = (try? context.fetch(taskDescriptor)) ?? []
        let habits = (try? context.fetch(habitDescriptor)) ?? []
        let habitEntries = (try? context.fetch(FetchDescriptor<HabitEntry>())) ?? []
        let special = (try? context.fetch(dateDescriptor)) ?? []
        let goals = (try? context.fetch(goalDescriptor)) ?? []
        let milestones = (try? context.fetch(milestoneDescriptor)) ?? []

        // 1. Calendar Events
        for event in events {
            let occurrences = CalendarEngine.occurrences(events: [event], from: now, to: cal.date(byAdding: .day, value: 60, to: now) ?? now.addingTimeInterval(60 * 86400), calendar: cal)
            for occurrence in occurrences {
                for offset in Set(event.reminderMinutes).sorted() where offset >= 0 {
                    let trigger = Self.eventTriggerDate(start: occurrence.start, isAllDay: event.isAllDay, offsetMinutes: offset, calendar: cal)
                    guard trigger > now else { continue }
                    let content = UNMutableNotificationContent()
                    let hide = !showSensitiveContent && (event.privacy == "私密" || event.privacy == "private")
                    content.title = hide || event.title.isEmpty ? "日程提醒" : event.title
                    if event.isAllDay {
                        let daysBefore = offset >= 1440 ? offset / 1440 : 0
                        content.body = hide
                            ? (daysBefore == 0 ? "今日有全天日程" : "还有 \(daysBefore) 天开始")
                            : (daysBefore == 0 ? "全天日程 · \(event.location.isEmpty ? event.category : event.location)" : "还有 \(daysBefore) 天" + (event.location.isEmpty ? "" : " · \(event.location)"))
                    } else {
                        content.body = hide
                            ? (offset == 0 ? "日程即将开始" : "还有 \(Self.reminderLabel(offset))")
                            : (offset == 0 ? "现在开始 · \(event.location.isEmpty ? event.category : event.location)" : "还有 \(Self.reminderLabel(offset))" + (event.location.isEmpty ? "" : " · \(event.location)"))
                    }
                    content.sound = Self.isQuiet(trigger) ? nil : .default
                    content.categoryIdentifier = "EVENT"
                    content.threadIdentifier = "calendar.\(event.calendarID?.uuidString ?? "personal")"
                    content.userInfo = ["entity": "event", "id": event.id.uuidString, "occurrence": occurrence.start.timeIntervalSince1970]
                    pending.append((trigger, UNNotificationRequest(identifier: "event.\(event.id.uuidString).\(Int(occurrence.start.timeIntervalSince1970)).\(offset)", content: content, trigger: Self.trigger(for: trigger, calendar: cal))))
                }
            }
        }

        // 2. Tasks
        for task in tasks {
            guard let due = task.dueAt, due > now, task.reminderMinutes >= 0 else { continue }
            let trigger = due.addingTimeInterval(-Double(task.reminderMinutes * 60))
            guard trigger > now else { continue }
            let content = UNMutableNotificationContent()
            content.title = "待办提醒"
            content.body = showSensitiveContent ? task.title : "有一项待办即将到期。"
            content.sound = Self.isQuiet(trigger) ? nil : .default
            content.categoryIdentifier = "TASK"
            content.userInfo = ["entity": "task", "id": task.id.uuidString]
            pending.append((trigger, UNNotificationRequest(identifier: "task.\(task.id.uuidString)", content: content, trigger: Self.trigger(for: trigger, calendar: cal))))
        }

        // 3. Habits (10 days lookahead per habit so they don't crowd the 64-slot limit)
        for habit in habits {
            var cursor = now
            for _ in 0..<10 {
                guard let next = Self.nextHabitReminder(habit, after: cursor, calendar: cal) else { break }
                cursor = next.addingTimeInterval(60)
                guard Self.shouldRemindHabit(habit, on: next, entries: habitEntries, now: now, calendar: cal) else { continue }
                let content = UNMutableNotificationContent()
                content.title = "习惯打卡"
                content.body = showSensitiveContent ? "今天记得：\(habit.title)" : "今天有一个习惯等你完成。"
                content.sound = Self.isQuiet(next) ? nil : .default
                content.categoryIdentifier = "HABIT"
                content.userInfo = ["entity": "habit", "id": habit.id.uuidString]
                pending.append((next, UNNotificationRequest(identifier: "habit.\(habit.id.uuidString).\(Int(cal.startOfDay(for: next).timeIntervalSince1970))", content: content, trigger: Self.trigger(for: next, calendar: cal))))
            }
        }

        // 4. Important Dates (Birthdays / Anniversaries / Countdowns)
        for item in special where item.reminderDays >= 0 {
            let target = Self.nextImportantDate(item, after: now, calendar: cal)
            let trigger = cal.date(byAdding: .day, value: -item.reminderDays, to: target).flatMap { cal.date(bySettingHour: 9, minute: 0, second: 0, of: $0) }
            guard let trigger, trigger > now else { continue }
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: trigger), to: cal.startOfDay(for: target)).day ?? 0
            let content = UNMutableNotificationContent()
            content.title = item.isPrivate ? "重要日期提醒" : item.title
            content.body = days == 0 ? "重要日期就在今天" : "还有 \(days) 天"
            content.sound = Self.isQuiet(trigger) ? nil : .default
            content.userInfo = ["entity": "importantDate", "id": item.id.uuidString]
            pending.append((trigger, UNNotificationRequest(identifier: "date.\(item.id.uuidString).\(Int(target.timeIntervalSince1970))", content: content, trigger: Self.trigger(for: trigger, calendar: cal))))
        }

        // 5. Goals & Milestones
        if settings.goalReminders {
            let activeGoalsByID = Dictionary(uniqueKeysWithValues: goals.map { ($0.id, $0) })
            for goal in goals {
                guard let trigger = Self.goalReminderTriggerDate(dueAt: goal.dueAt, reminderDays: settings.goalReminderDays, now: now, calendar: cal) else { continue }
                let days = cal.dateComponents([.day], from: cal.startOfDay(for: trigger), to: cal.startOfDay(for: goal.dueAt)).day ?? 0
                let content = UNMutableNotificationContent()
                content.title = goal.isProject ? "项目截止提醒" : "目标截止提醒"
                let percent = Int(min(1, max(0, goal.progress)) * 100)
                if showSensitiveContent {
                    content.body = days == 0 ? "「\(goal.title)」今天截止，当前进度 \(percent)%。" : "「\(goal.title)」还有 \(days) 天截止，当前进度 \(percent)%。"
                } else {
                    content.body = days == 0 ? "有一项目标今天截止，当前进度 \(percent)%。" : "有一项目标还有 \(days) 天截止。"
                }
                content.sound = Self.isQuiet(trigger) ? nil : .default
                content.userInfo = ["entity": "goal", "id": goal.id.uuidString]
                pending.append((trigger, UNNotificationRequest(identifier: "goal.\(goal.id.uuidString)", content: content, trigger: Self.trigger(for: trigger, calendar: cal))))
            }
            for step in milestones {
                guard let parent = activeGoalsByID[step.goalID] else { continue }
                guard let trigger = Self.goalReminderTriggerDate(dueAt: step.dueAt, reminderDays: settings.goalReminderDays, now: now, calendar: cal) else { continue }
                let days = cal.dateComponents([.day], from: cal.startOfDay(for: trigger), to: cal.startOfDay(for: step.dueAt)).day ?? 0
                let content = UNMutableNotificationContent()
                content.title = "里程碑提醒"
                if showSensitiveContent {
                    content.body = days == 0 ? "「\(parent.title)」的里程碑「\(step.title)」今天到期。" : "「\(parent.title)」的里程碑「\(step.title)」还有 \(days) 天到期。"
                } else {
                    content.body = days == 0 ? "有一个目标里程碑今天到期。" : "有一个目标里程碑还有 \(days) 天到期。"
                }
                content.sound = Self.isQuiet(trigger) ? nil : .default
                content.userInfo = ["entity": "milestone", "id": parent.id.uuidString]
                pending.append((trigger, UNNotificationRequest(identifier: "milestone.\(step.id.uuidString)", content: content, trigger: Self.trigger(for: trigger, calendar: cal))))
            }
        }

        // 6. Holidays
        if settings.holidayNotifications {
            let holidaySchedules = Self.upcomingHolidaySchedules(
                from: now,
                daysAhead: 90,
                mode: settings.holidayReminderMode,
                hour: settings.holidayReminderHour,
                calendar: cal
            )
            for item in holidaySchedules {
                let content = UNMutableNotificationContent()
                content.title = item.title
                content.body = item.body
                content.sound = Self.isQuiet(item.triggerDate) ? nil : .default
                content.threadIdentifier = "calendar.holidays"
                content.userInfo = [
                    "entity": "holiday",
                    "date": item.holidayDate.timeIntervalSince1970,
                    "name": item.names.joined(separator: "、")
                ]
                pending.append((item.triggerDate, UNNotificationRequest(identifier: item.identifier, content: content, trigger: Self.trigger(for: item.triggerDate, calendar: cal))))
            }
        }

        // 7. Overdue Tasks Summary
        if settings.overdueReminders {
            let overdueCount = tasks.filter { $0.parentID == nil && ($0.dueAt.map { $0 < now } ?? false) }.count
            if overdueCount > 0, let next = Self.nextDailySummary(after: now, calendar: cal, hour: 10, minute: 0) {
                let content = UNMutableNotificationContent()
                content.title = "逾期待办提醒"
                content.body = "你有 \(overdueCount) 项待办已逾期，记得及时处理。"
                content.sound = Self.isQuiet(next) ? nil : .default
                content.userInfo = ["entity": "overdue"]
                pending.append((next, UNNotificationRequest(identifier: "overdue.tasks", content: content, trigger: Self.trigger(for: next, calendar: cal))))
            }
        }

        // 8. Morning Briefing & Evening Daily Summary (with live counts & holidays)
        if settings.morningBriefing, let next = Self.nextDailySummary(after: now, calendar: cal, hour: settings.morningBriefingHour, minute: 0) {
            let targetDay = cal.startOfDay(for: next)
            let dayEnd = cal.date(byAdding: .day, value: 1, to: targetDay) ?? targetDay.addingTimeInterval(86400)
            let dayEvents = CalendarEngine.occurrences(events: events, from: targetDay, to: dayEnd, calendar: cal).count
            let dayTasks = tasks.filter { $0.parentID == nil && $0.dueAt.map { cal.isDate($0, inSameDayAs: targetDay) } == true }.count
            let dayHolidays = HolidayEngine.holidays(on: targetDay, calendar: cal)
            let content = UNMutableNotificationContent()
            content.title = "今日安排"
            content.body = Self.briefingBody(eventCount: dayEvents, taskCount: dayTasks, holidays: dayHolidays, isMorning: true)
            content.sound = Self.isQuiet(next) ? nil : .default
            content.userInfo = ["entity": "morningBriefing"]
            pending.append((next, UNNotificationRequest(identifier: "briefing.morning", content: content, trigger: Self.trigger(for: next, calendar: cal))))
        }

        if settings.dailySummary, let next = Self.nextDailySummary(after: now, calendar: cal, hour: settings.dailySummaryHour, minute: 0) {
            let summaryDay = cal.startOfDay(for: next)
            let tomorrow = cal.date(byAdding: .day, value: 1, to: summaryDay) ?? summaryDay.addingTimeInterval(86400)
            let tomorrowEnd = cal.date(byAdding: .day, value: 1, to: tomorrow) ?? tomorrow.addingTimeInterval(86400)
            let tomorrowEvents = CalendarEngine.occurrences(events: events, from: tomorrow, to: tomorrowEnd, calendar: cal).count
            let tomorrowTasks = tasks.filter { $0.parentID == nil && $0.dueAt.map { cal.isDate($0, inSameDayAs: tomorrow) } == true }.count
            let tomorrowHolidays = HolidayEngine.holidays(on: tomorrow, calendar: cal)
            let content = UNMutableNotificationContent()
            content.title = "明日安排"
            content.body = Self.briefingBody(eventCount: tomorrowEvents, taskCount: tomorrowTasks, holidays: tomorrowHolidays, isMorning: false)
            content.sound = Self.isQuiet(next) ? nil : .default
            content.userInfo = ["entity": "summary"]
            pending.append((next, UNNotificationRequest(identifier: "summary.daily", content: content, trigger: Self.trigger(for: next, calendar: cal))))
        }

        // Keep the nearest 64 requests, below iOS's pending local notification limit.
        errorMessage = nil
        var addedCount = 0
        for (_, request) in pending.sorted(by: { $0.0 < $1.0 }).prefix(availableSlots) {
            do {
                try await center.add(request)
                addedCount += 1
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        scheduledCount = preservedCount + addedCount
    }

    func scheduleTask(_ task: TodoItem, requestPermissionIfNeeded: Bool = false) async {
        center.removePendingNotificationRequests(withIdentifiers: ["task.\(task.id.uuidString)"])
        let authorized: Bool
        if requestPermissionIfNeeded {
            authorized = await requestAuthorizationIfNeeded()
        } else {
            await refreshAuthorization()
            authorized = authorization == .authorized || authorization == .provisional
        }
        guard authorized, task.deletedAt == nil, !task.isCompleted, task.status != "cancelled", task.reminderMinutes >= 0, let due = task.dueAt else { return }
        let date = due.addingTimeInterval(-Double(task.reminderMinutes * 60))
        guard date > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = "待办提醒"
        content.body = showSensitiveContent ? task.title : "有一项待办即将到期。"
        content.sound = Self.isQuiet(date) ? nil : .default
        content.categoryIdentifier = "TASK"
        content.userInfo = ["entity": "task", "id": task.id.uuidString]
        try? await center.add(UNNotificationRequest(identifier: "task.\(task.id.uuidString)", content: content, trigger: Self.trigger(for: date, calendar: AppSettings.shared.calendar)))
        await refreshAuthorization()
    }

    func scheduleFocus(end: Date, title: String) async {
        guard await requestAuthorizationIfNeeded(), end > Date() else { return }
        center.removePendingNotificationRequests(withIdentifiers: ["focus.timer"])
        let content = UNMutableNotificationContent()
        content.title = "专注时间结束"
        content.body = title.isEmpty || !showSensitiveContent ? "专注结束了，起来休息一下吧。" : "完成：\(title)。该休息一下了。"
        content.sound = Self.isQuiet(end) ? nil : .default
        content.userInfo = ["entity": "focus"]
        try? await center.add(UNNotificationRequest(identifier: "focus.timer", content: content, trigger: Self.trigger(for: end, calendar: AppSettings.shared.calendar)))
        await refreshAuthorization()
    }

    func cancelFocus() {
        center.removePendingNotificationRequests(withIdentifiers: ["focus.timer"])
        Task { await refreshAuthorization() }
    }

    func sendTestNotification() async -> Bool {
        guard await requestAuthorizationIfNeeded() else {
            errorMessage = "未开启系统通知权限，请在系统设置中允许时序 Calendar 发送通知。"
            return false
        }
        let content = UNMutableNotificationContent()
        content.title = "时序 Calendar 通知正常"
        content.body = "这是一条测试通知，日程、待办、习惯、目标与节日提醒已准备就绪。"
        content.sound = .default
        content.userInfo = ["entity": "test"]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: "test.\(UUID().uuidString)", content: content, trigger: trigger))
            errorMessage = nil
            await refreshAuthorization()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func snooze(identifier: String, minutes: Int = 10) async {
        let delivered = await center.deliveredNotifications().first { $0.request.identifier == identifier }
        guard let delivered else { return }
        let content = delivered.request.content.mutableCopy() as? UNMutableNotificationContent ?? UNMutableNotificationContent()
        content.title = "稍后提醒"
        try? await center.add(UNNotificationRequest(identifier: "snooze.\(UUID().uuidString)", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(max(1, minutes) * 60), repeats: false)))
        await refreshAuthorization()
    }

    func remove(identifier: String) async {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
        await refreshAuthorization()
    }

    static func trigger(for date: Date, calendar: Calendar) -> UNCalendarNotificationTrigger {
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        components.timeZone = calendar.timeZone
        return UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
    }

    static func eventTriggerDate(start: Date, isAllDay: Bool, offsetMinutes: Int, calendar: Calendar) -> Date {
        guard isAllDay else {
            return start.addingTimeInterval(-Double(offsetMinutes * 60))
        }
        let anchor = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: calendar.startOfDay(for: start)) ?? start
        if offsetMinutes == 0 { return anchor }
        if offsetMinutes % 1440 == 0 {
            let days = offsetMinutes / 1440
            return calendar.date(byAdding: .day, value: -days, to: anchor) ?? anchor.addingTimeInterval(-Double(offsetMinutes * 60))
        }
        return anchor.addingTimeInterval(-Double(offsetMinutes * 60))
    }

    static func upcomingHolidaySchedules(from now: Date, daysAhead: Int, mode: Int, hour: Int, calendar: Calendar) -> [HolidayReminderSchedule] {
        let leadDays: [Int]
        switch mode {
        case 0: leadDays = [0]
        case 1: leadDays = [1]
        default: leadDays = [1, 0]
        }
        let todayStart = calendar.startOfDay(for: now)
        let clampedHour = min(23, max(0, hour))
        var results: [HolidayReminderSchedule] = []
        for offset in 0...max(0, daysAhead) {
            guard let holidayDay = calendar.date(byAdding: .day, value: offset, to: todayStart) else { continue }
            let holidays = HolidayEngine.holidays(on: holidayDay, calendar: calendar)
            guard !holidays.isEmpty else { continue }
            let names = holidays.map(\.name)
            let dayStamp = Int(holidayDay.timeIntervalSince1970)
            for before in leadDays {
                guard let remindDay = calendar.date(byAdding: .day, value: -before, to: holidayDay),
                      let triggerDate = calendar.date(bySettingHour: clampedHour, minute: 0, second: 0, of: remindDay),
                      triggerDate > now else { continue }
                results.append(HolidayReminderSchedule(
                    identifier: "holiday.\(dayStamp).\(before)",
                    triggerDate: triggerDate,
                    holidayDate: holidayDay,
                    names: names,
                    daysBefore: before
                ))
            }
        }
        return results.sorted { $0.triggerDate < $1.triggerDate }
    }

    static func goalReminderTriggerDate(dueAt: Date, reminderDays: Int, now: Date, calendar: Calendar) -> Date? {
        guard reminderDays >= 0 else { return nil }
        let dueDay = calendar.startOfDay(for: dueAt)
        guard let remindDay = calendar.date(byAdding: .day, value: -reminderDays, to: dueDay),
              let trigger = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: remindDay),
              trigger > now else { return nil }
        return trigger
    }

    static func reminderLabel(_ minutes: Int) -> String {
        minutes <= 0 ? "0 分钟" : minutes < 60 ? "\(minutes) 分钟" : minutes % 60 == 0 ? "\(minutes / 60) 小时" : "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }

    static func nextDailySummary(after now: Date, calendar: Calendar, hour: Int = 21, minute: Int = 0) -> Date? {
        calendar.nextDate(after: now, matching: DateComponents(hour: min(23, max(0, hour)), minute: min(59, max(0, minute))), matchingPolicy: .nextTime)
    }

    static func isQuiet(_ date: Date) -> Bool {
        let settings = AppSettings.shared
        guard settings.quietHours else { return false }
        let hour = settings.calendar.component(.hour, from: date)
        if settings.quietStart == settings.quietEnd { return true }
        return settings.quietStart < settings.quietEnd ? (hour >= settings.quietStart && hour < settings.quietEnd) : (hour >= settings.quietStart || hour < settings.quietEnd)
    }

    static func briefingBody(eventCount: Int, taskCount: Int, holidays: [CalendarHoliday], isMorning: Bool) -> String {
        let prefix = isMorning ? "今天" : "明天"
        var parts: [String] = []
        if eventCount > 0 { parts.append("\(eventCount) 项日程") }
        if taskCount > 0 { parts.append("\(taskCount) 项待办") }
        let scheduleText = parts.isEmpty ? "\(prefix)暂无日程和待办" : "\(prefix)有 " + parts.joined(separator: "、")
        if !holidays.isEmpty {
            let names = holidays.map(\.name).joined(separator: "、")
            return "\(scheduleText)，\(prefix)是\(names)。"
        }
        return parts.isEmpty ? "\(scheduleText)，轻松安排时间吧。" : "\(scheduleText)，打开时序 Calendar 查看详情。"
    }

    static func nextImportantDate(_ date: ImportantDate, after now: Date, calendar: Calendar) -> Date {
        ImportantDateMath.nextDate(for: date.date, yearly: date.repeatsYearly, isLunar: date.isLunar, now: now, calendar: calendar)
    }

    private static func nextHabitReminder(_ habit: Habit, after now: Date, calendar: Calendar) -> Date? {
        for day in 0...7 {
            guard let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)),
                  let timed = calendar.date(bySettingHour: habit.reminderHour, minute: habit.reminderMinute, second: 0, of: date),
                  timed > now else { continue }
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
