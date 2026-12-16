import Foundation

struct CalendarHoliday: Hashable, Identifiable {
    let name: String
    var id: String { name }
}

struct CommonHolidayCatalog: Decodable {
    let startYear: Int
    let endYear: Int
    let fixed: [String: String]
    let lunar: [String: String]
    let weekdays: [WeekdayHolidayRule]
    let dates: [String: [String]]
}

struct WeekdayHolidayRule: Decodable {
    let name: String
    let month: Int
    let weekday: Int // ISO: Monday = 1, Sunday = 7
    let ordinal: Int
}

enum HolidayEngine {
    static let catalog: CommonHolidayCatalog? = {
        guard let url = Bundle.main.url(forResource: "common-holidays", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CommonHolidayCatalog.self, from: data)
    }()

    static func holidays(on date: Date, calendar: Calendar = .current) -> [CalendarHoliday] {
        // Use the displayed civil date, including when its time zone differs from the device.
        var civil = Calendar(identifier: .gregorian)
        civil.timeZone = calendar.timeZone
        let year = civil.component(.year, from: date)
        let month = civil.component(.month, from: date)
        let day = civil.component(.day, from: date)
        var result = traditionalHolidays(on: date, calendar: civil)
        if let name = catalog?.fixed[String(format: "%02d-%02d", month, day)] {
            result.append(CalendarHoliday(name: name))
        }
        for rule in catalog?.weekdays ?? [] where rule.month == month {
            if let occurrence = weekdayDate(year: year, month: rule.month, weekday: rule.weekday,
                                            ordinal: rule.ordinal, calendar: civil),
               civil.isDate(date, inSameDayAs: occurrence) {
                result.append(CalendarHoliday(name: rule.name))
            }
        }
        let key = String(format: "%04d-%02d-%02d", year, month, day)
        result += (catalog?.dates[key] ?? []).map { CalendarHoliday(name: $0) }
        // A festival is one entry, even when multiple rules name it.
        var seen: Set<String> = []
        return result.filter { seen.insert($0.name).inserted }
    }

    static func traditionalHolidays(on date: Date, calendar: Calendar) -> [CalendarHoliday] {
        var lunar = Calendar(identifier: .chinese)
        lunar.timeZone = calendar.timeZone
        let parts = lunar.dateComponents([.month, .day, .isLeapMonth], from: date)
        let key = String(format: "%02d-%02d", parts.month ?? 0, parts.day ?? 0)
        var result: [CalendarHoliday] = []
        if parts.isLeapMonth != true, let name = catalog?.lunar[key] {
            result.append(CalendarHoliday(name: name))
        }
        // Lunar New Year's Eve can be day 29 or 30; inspect the following day.
        if let tomorrow = lunar.date(byAdding: .day, value: 1, to: date) {
            let next = lunar.dateComponents([.month, .day, .isLeapMonth], from: tomorrow)
            if next.month == 1 && next.day == 1 && next.isLeapMonth != true {
                result.append(CalendarHoliday(name: "除夕"))
            }
        }
        return result
    }

    static func weekdayDate(year: Int, month: Int, weekday: Int, ordinal: Int, calendar: Calendar) -> Date? {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: first) else { return nil }
        let wanted = weekday % 7 + 1
        let day: Int
        if ordinal > 0 {
            day = 1 + (wanted - calendar.component(.weekday, from: first) + 7) % 7 + 7 * (ordinal - 1)
        } else {
            guard let last = calendar.date(byAdding: .day, value: range.count - 1, to: first) else { return nil }
            day = range.count - (calendar.component(.weekday, from: last) - wanted + 7) % 7 + 7 * (ordinal + 1)
        }
        guard range.contains(day) else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }
}
