import Foundation

struct WidgetSnapshot: Codable {
    var updatedAt: Date
    var date: Date
    var weekday: String
    var dayNumber: Int
    var todayEvents: [WidgetEvent] = []
    var scheduledEvents: [WidgetEvent] = []
    var todayCount: Int? = nil
    var timeZoneID: String = TimeZone.current.identifier
    var use24Hour: Bool? = nil
    var showSensitiveContent: Bool = false
    var nextSpecialTitle: String?
    var nextSpecialDate: Date?
    var nextSpecialDays: Int?
}

struct WidgetEvent: Codable, Identifiable {
    var id: String
    var title: String
    var startAt: Date
    var endAt: Date
    var colorHex: String
}
