import SwiftUI
import Combine

@MainActor final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    @Published var appearance: String { didSet { UserDefaults.standard.set(appearance, forKey: "appearance") } }
    @Published var accentHex: String { didSet { UserDefaults.standard.set(accentHex, forKey: "accentHex") } }
    @Published var wallpaper: Int { didSet { UserDefaults.standard.set(wallpaper, forKey: "wallpaper") } }
    @Published var backgroundStrength: Double { didSet { UserDefaults.standard.set(backgroundStrength, forKey: "backgroundStrength") } }
    @Published var weekStartsMonday: Bool { didSet { UserDefaults.standard.set(weekStartsMonday, forKey: "weekStartsMonday") } }
    @Published var showLunar: Bool { didSet { UserDefaults.standard.set(showLunar, forKey: "showLunar") } }
    @Published var showHolidays: Bool { didSet { UserDefaults.standard.set(showHolidays, forKey: "showHolidays") } }
    @Published var showWeekNumbers: Bool { didSet { UserDefaults.standard.set(showWeekNumbers, forKey: "showWeekNumbers") } }
    @Published var use24Hour: Bool { didSet { UserDefaults.standard.set(use24Hour, forKey: "use24Hour") } }
    @Published var timeZoneID: String { didSet { UserDefaults.standard.set(timeZoneID, forKey: "timeZoneID") } }
    @Published var workStart: Int { didSet { UserDefaults.standard.set(workStart, forKey: "workStart") } }
    @Published var workEnd: Int { didSet { UserDefaults.standard.set(workEnd, forKey: "workEnd") } }
    @Published var workdays: [Int] { didSet { UserDefaults.standard.set(workdays, forKey: "workdays") } }
    @Published var focusMinutes: Int { didSet { UserDefaults.standard.set(focusMinutes, forKey: "focusMinutes") } }
    @Published var breakMinutes: Int { didSet { UserDefaults.standard.set(breakMinutes, forKey: "breakMinutes") } }
    @Published var longBreakMinutes: Int { didSet { UserDefaults.standard.set(longBreakMinutes, forKey: "longBreakMinutes") } }
    @Published var cloudEnabled: Bool { didSet { UserDefaults.standard.set(cloudEnabled, forKey: "cloudEnabled") } }
    @Published var displayName: String { didSet { UserDefaults.standard.set(displayName, forKey: "displayName") } }
    @Published var avatarData: Data? { didSet {
        if let avatarData { UserDefaults.standard.set(avatarData, forKey: "profileAvatarData") }
        else { UserDefaults.standard.removeObject(forKey: "profileAvatarData") }
    } }
    @Published var dailySummary: Bool { didSet { UserDefaults.standard.set(dailySummary, forKey: "dailySummary") } }
    @Published var dailySummaryHour: Int { didSet { UserDefaults.standard.set(dailySummaryHour, forKey: "dailySummaryHour") } }
    @Published var morningBriefing: Bool { didSet { UserDefaults.standard.set(morningBriefing, forKey: "morningBriefing") } }
    @Published var morningBriefingHour: Int { didSet { UserDefaults.standard.set(morningBriefingHour, forKey: "morningBriefingHour") } }
    @Published var holidayNotifications: Bool { didSet { UserDefaults.standard.set(holidayNotifications, forKey: "holidayNotifications") } }
    @Published var holidayReminderMode: Int { didSet { UserDefaults.standard.set(holidayReminderMode, forKey: "holidayReminderMode") } }
    @Published var holidayReminderHour: Int { didSet { UserDefaults.standard.set(holidayReminderHour, forKey: "holidayReminderHour") } }
    @Published var goalReminders: Bool { didSet { UserDefaults.standard.set(goalReminders, forKey: "goalReminders") } }
    @Published var goalReminderDays: Int { didSet { UserDefaults.standard.set(goalReminderDays, forKey: "goalReminderDays") } }
    @Published var overdueReminders: Bool { didSet { UserDefaults.standard.set(overdueReminders, forKey: "overdueReminders") } }
    @Published var quietHours: Bool { didSet { UserDefaults.standard.set(quietHours, forKey: "quietHours") } }
    @Published var quietStart: Int { didSet { UserDefaults.standard.set(quietStart, forKey: "quietStart") } }
    @Published var quietEnd: Int { didSet { UserDefaults.standard.set(quietEnd, forKey: "quietEnd") } }
    var colorScheme: ColorScheme? { appearance == "system" ? nil : (appearance == "dark" ? .dark : .light) }
    var accent: Color { Color(hex: accentHex) }
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.firstWeekday = weekStartsMonday ? 2 : 1
        calendar.timeZone = TimeZone(identifier: timeZoneID) ?? .current
        return calendar
    }
    private init() {
        let d = UserDefaults.standard
        Self.registerCalendarDisplayDefaults(in: d)
        Self.registerNotificationDefaults(in: d)
        appearance = d.string(forKey: "appearance") ?? "system"
        accentHex = d.string(forKey: "accentHex") ?? "3978FF"
        wallpaper = d.integer(forKey: "wallpaper")
        backgroundStrength = min(0.35, max(0, d.object(forKey: "backgroundStrength") as? Double ?? 0.05))
        weekStartsMonday = d.bool(forKey: "weekStartsMonday")
        showLunar = d.bool(forKey: "showLunar")
        showHolidays = d.bool(forKey: "showHolidays")
        showWeekNumbers = d.bool(forKey: "showWeekNumbers")
        use24Hour = d.object(forKey: "use24Hour") as? Bool ?? true
        timeZoneID = d.string(forKey: "timeZoneID") ?? TimeZone.current.identifier
        workStart = d.object(forKey: "workStart") as? Int ?? 9
        workEnd = d.object(forKey: "workEnd") as? Int ?? 18
        workdays = d.array(forKey: "workdays") as? [Int] ?? [2,3,4,5,6]
        focusMinutes = d.object(forKey: "focusMinutes") as? Int ?? 25
        breakMinutes = d.object(forKey: "breakMinutes") as? Int ?? 5
        longBreakMinutes = d.object(forKey: "longBreakMinutes") as? Int ?? 15
        cloudEnabled = BuildCapabilities.cloudKit && d.bool(forKey: "cloudEnabled")
        displayName = d.string(forKey: "displayName") ?? "阳光下的猫"
        avatarData = d.data(forKey: "profileAvatarData")
        dailySummary = d.bool(forKey: "dailySummary")
        dailySummaryHour = d.object(forKey: "dailySummaryHour") as? Int ?? 21
        morningBriefing = d.bool(forKey: "morningBriefing")
        morningBriefingHour = d.object(forKey: "morningBriefingHour") as? Int ?? 8
        holidayNotifications = d.bool(forKey: "holidayNotifications")
        holidayReminderMode = d.object(forKey: "holidayReminderMode") as? Int ?? 2
        holidayReminderHour = d.object(forKey: "holidayReminderHour") as? Int ?? 9
        goalReminders = d.bool(forKey: "goalReminders")
        goalReminderDays = d.object(forKey: "goalReminderDays") as? Int ?? 1
        overdueReminders = d.bool(forKey: "overdueReminders")
        quietHours = d.bool(forKey: "quietHours")
        quietStart = d.object(forKey: "quietStart") as? Int ?? 22
        quietEnd = d.object(forKey: "quietEnd") as? Int ?? 8
    }

    static func registerCalendarDisplayDefaults(in defaults: UserDefaults) {
        // Registration also repairs existing installations where the old bool
        // lookup returned false for a missing key. Explicit user choices survive.
        defaults.register(defaults: ["showLunar": true, "showHolidays": true])
    }

    static func registerNotificationDefaults(in defaults: UserDefaults) {
        defaults.register(defaults: [
            "showSensitiveNotifications": true,
            "holidayNotifications": true,
            "holidayReminderMode": 2,
            "holidayReminderHour": 9,
            "goalReminders": true,
            "goalReminderDays": 1,
            "overdueReminders": true,
            "dailySummaryHour": 21,
            "morningBriefingHour": 8
        ])
    }
}
