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

enum StatutoryDayKind: Equatable {
    case rest // 休
    case work // 班 (调休上班)
    var badge: String { self == .rest ? "休" : "班" }
    var label: String { self == .rest ? "法定休息日" : "调休上班日" }
}

enum HolidayEngine {
    // China statutory holiday arrangements, State Council General Office notices:
    // 2026: 国办发明电〔2025〕7号 (2025-11-04)
    // 2027: 国办发明电〔2026〕10号 (2026-11-05), gov.cn/zhengce/content/202611/content_7085101.htm
    // Rest ranges are inclusive (year, month, firstDay, lastDay); workdays are 调休上班 days.
    private static let statutoryRestRanges: [(Int, Int, Int, Int)] = [
        // 2026: 元旦3 春节9 清明3 劳动5 端午3 中秋3 国庆7
        (2026,1,1,3),(2026,2,15,23),(2026,4,4,6),(2026,5,1,5),(2026,6,19,21),(2026,9,25,27),(2026,10,1,7),
        // 2027: 元旦3 春节9 清明3 劳动5 端午1 中秋1 国庆7
        (2027,1,1,3),(2027,2,5,13),(2027,4,3,5),(2027,5,1,5),(2027,6,9,9),(2027,9,15,15),(2027,10,1,7),
    ]
    private static let statutoryWorkdays: Set<String> = [
        "2026-01-04","2026-02-14","2026-02-28","2026-05-09","2026-09-20","2026-10-10",
        "2027-01-31","2027-02-14","2027-05-08","2027-09-26","2027-10-09",
    ]

    static func statutoryKind(on date: Date, calendar: Calendar = .current) -> StatutoryDayKind? {
        var civil = Calendar(identifier: .gregorian)
        civil.timeZone = calendar.timeZone
        let year = civil.component(.year, from: date)
        let month = civil.component(.month, from: date)
        let day = civil.component(.day, from: date)
        if statutoryWorkdays.contains(String(format: "%04d-%02d-%02d", year, month, day)) { return .work }
        for range in statutoryRestRanges where range.0 == year && range.1 == month && (range.2...range.3).contains(day) {
            return .rest
        }
        return nil
    }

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

    private static let solarTermNames = [
        "小寒", "大寒", "立春", "雨水", "惊蛰", "春分",
        "清明", "谷雨", "立夏", "小满", "芒种", "夏至",
        "小暑", "大暑", "立秋", "处暑", "白露", "秋分",
        "寒露", "霜降", "立冬", "小雪", "大雪", "冬至"
    ]
    private static let solarTermMinutes: [Double] = [
        0, 21208, 42467, 63836, 85337, 107014,
        128867, 150921, 173149, 195551, 218072, 240693,
        263343, 285989, 308563, 331033, 353350, 375494,
        397447, 419210, 440795, 462224, 483532, 504758
    ]

    static func solarTerm(on date: Date, calendar: Calendar = .current) -> String? {
        var civil = Calendar(identifier: .gregorian)
        civil.timeZone = calendar.timeZone
        let year = civil.component(.year, from: date)
        let month = civil.component(.month, from: date)
        let day = civil.component(.day, from: date)
        guard (1901...2099).contains(year) else { return nil }
        let key = String(format: "%04d-%02d-%02d", year, month, day)
        if let dated = catalog?.dates[key] {
            if dated.contains("清明节") { return "清明" }
            if dated.contains("冬至") { return "冬至" }
        }
        // Check the two solar terms belonging to this Gregorian month.
        let base = Date(timeIntervalSince1970: -2_208_549_300) // 1900-01-06 02:05:00 UTC
        for index in [(month - 1) * 2, (month - 1) * 2 + 1] {
            let termName = solarTermNames[index]
            if (termName == "清明" || termName == "冬至"),
               let start = catalog?.startYear, let end = catalog?.endYear, (start...end).contains(year) {
                continue
            }
            let seconds = 31_556_925.9747 * Double(year - 1900) + solarTermMinutes[index] * 60.0
            let moment = base.addingTimeInterval(seconds)
            if civil.component(.year, from: moment) == year &&
               civil.component(.month, from: moment) == month &&
               civil.component(.day, from: moment) == day {
                return termName
            }
        }
        return nil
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
