import Foundation

struct CalendarHoliday: Codable, Hashable, Identifiable {
    let name: String
    let country: String
    let kind: String
    var regions: [String] = []

    var id: String { [country, name, regions.joined(separator: ",")].joined(separator: "|") }
    var countryName: String {
        if country == "UN" { return "国际纪念日" }
        if country == "GLOBAL" { return "民俗节日" }
        return Locale(identifier: "zh_CN").localizedString(forRegionCode: country) ?? country
    }
    var kindName: String {
        switch kind {
        case "traditional": return "传统节日"
        case "public": return regions.isEmpty ? "公共假日" : "地区公共假日"
        case "unofficial", "culture": return "民俗纪念日"
        case "international": return "国际日 / 国际周"
        case "half_day": return "部分人群 / 半日假"
        case "optional", "optional_women": return "可选假日"
        case "government": return "政府机关假日"
        case "armed_forces": return "军队纪念日 / 假日"
        case "de_facto": return "惯例假日"
        default: return "宗教 / 社群节日"
        }
    }
    var scope: String {
        countryName + " · " + kindName + (regions.isEmpty ? "" : " · 地区：" + regions.joined(separator: "、"))
    }
    fileprivate var priority: Int {
        if country == "CN" { return kind == "traditional" ? 0 : 1 }
        if country == "GLOBAL" { return 2 }
        if country == "UN" { return 3 }
        return 4
    }
    fileprivate var kindPriority: Int {
        switch kind {
        case "traditional": return 0
        case "public": return 1
        case "international", "culture", "unofficial": return 2
        case "half_day": return 3
        default: return 4
        }
    }
}

struct HolidayCatalog: Decodable {
    let startYear: Int
    let endYear: Int
    let countries: [String]
    let subdivisionCount: Int
    let generatorVersion: String
}

struct InternationalDayRule: Decodable {
    let name: String
    let month: Int
    let day: Int?
    let weekday: Int? // ISO: Monday = 1, Sunday = 7
    let ordinal: Int?
    let duration: Int?
    let interval: Int?
    let anchorYear: Int?

    func matches(_ date: Date, calendar: Calendar) -> Bool {
        let year = calendar.component(.year, from: date)
        if let interval, let anchorYear, (year - anchorYear) % interval != 0 { return false }
        let start: Date?
        if let weekday, let ordinal {
            start = HolidayEngine.weekdayDate(year: year, month: month, weekday: weekday, ordinal: ordinal, calendar: calendar)
        } else {
            start = calendar.date(from: DateComponents(year: year, month: month, day: day ?? 1))
        }
        guard let start, let end = calendar.date(byAdding: .day, value: duration ?? 1, to: start) else { return false }
        let current = calendar.startOfDay(for: date)
        return current >= start && current < end
    }
}

enum HolidayEngine {
    private final class YearSnapshot: Decodable {
        let year: Int
        let days: [String: [CalendarHoliday]]
    }
    private static let cache: NSCache<NSNumber, YearSnapshot> = {
        let cache = NSCache<NSNumber, YearSnapshot>()
        cache.countLimit = 3
        return cache
    }()
    static let catalog: HolidayCatalog? = load("holiday-catalog")
    static let internationalRules: [InternationalDayRule] = load("international-days") ?? []

    private static func load<T: Decodable>(_ name: String) -> T? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func hasSnapshot(for year: Int) -> Bool { snapshot(for: year) != nil }

    private static func snapshot(for year: Int) -> YearSnapshot? {
        guard let catalog, (catalog.startYear...catalog.endYear).contains(year) else { return nil }
        let key = NSNumber(value: year)
        if let cached = cache.object(forKey: key) { return cached }
        guard let loaded: YearSnapshot = load("world-holidays-\(year)"), loaded.year == year else { return nil }
        cache.setObject(loaded, forKey: key)
        return loaded
    }

    static func holidays(on date: Date, calendar: Calendar = .current) -> [CalendarHoliday] {
        // Both holiday keys and lunar calculations follow the displayed civil date,
        // even when the chosen calendar time zone differs from the device's zone.
        var civil = Calendar(identifier: .gregorian)
        civil.timeZone = calendar.timeZone
        let year = civil.component(.year, from: date)
        let month = civil.component(.month, from: date)
        let day = civil.component(.day, from: date)
        let key = String(format: "%02d-%02d", month, day)
        var result = traditionalHolidays(on: date, calendar: civil)
        result += commonHolidays(year: year, month: month, day: day, date: date, calendar: civil)
        result += internationalRules.filter { $0.matches(date, calendar: civil) }.map {
            CalendarHoliday(name: $0.name, country: "UN", kind: "international")
        }
        result += snapshot(for: year)?.days[key] ?? []
        var seen: Set<String> = []
        return result.sorted {
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            if $0.country != $1.country { return $0.country < $1.country }
            if $0.name != $1.name { return $0.name < $1.name }
            if $0.kindPriority != $1.kindPriority { return $0.kindPriority < $1.kindPriority }
            return $0.kind < $1.kind
        }.filter { seen.insert($0.id).inserted }
    }

    static func traditionalHolidays(on date: Date, calendar: Calendar) -> [CalendarHoliday] {
        var lunar = Calendar(identifier: .chinese)
        lunar.timeZone = calendar.timeZone
        let parts = lunar.dateComponents([.month, .day, .isLeapMonth], from: date)
        let names = ["1-1": "春节", "1-15": "元宵节", "2-2": "龙抬头", "3-3": "上巳节",
                     "5-5": "端午节", "7-7": "七夕节", "7-15": "中元节", "8-15": "中秋节",
                     "9-9": "重阳节", "10-1": "寒衣节", "10-15": "下元节", "12-8": "腊八节",
                     "12-23": "北方小年", "12-24": "南方小年"]
        var result: [CalendarHoliday] = []
        if parts.isLeapMonth != true, let name = names["\(parts.month ?? 0)-\(parts.day ?? 0)"] {
            result.append(CalendarHoliday(name: name, country: "CN", kind: "traditional"))
        }
        // Lunar New Year's Eve can be day 29 or 30; inspect the following day.
        if let tomorrow = lunar.date(byAdding: .day, value: 1, to: date) {
            let next = lunar.dateComponents([.month, .day, .isLeapMonth], from: tomorrow)
            if next.month == 1 && next.day == 1 && next.isLeapMonth != true {
                result.append(CalendarHoliday(name: "除夕", country: "CN", kind: "traditional"))
            }
        }
        return result
    }

    private static func commonHolidays(year: Int, month: Int, day: Int, date: Date, calendar: Calendar) -> [CalendarHoliday] {
        let fixed = ["2-14": "情人节", "4-1": "愚人节", "10-31": "万圣节前夜", "12-24": "平安夜", "12-25": "圣诞节", "12-31": "跨年夜"]
        let chinese = ["1-10": "中国人民警察节", "3-12": "植树节", "5-4": "青年节", "6-1": "儿童节",
                       "7-1": "建党节", "8-1": "建军节", "9-3": "中国人民抗日战争胜利纪念日",
                       "9-10": "教师节", "9-18": "九一八事变纪念日", "9-30": "烈士纪念日", "12-13": "国家公祭日"]
        let key = "\(month)-\(day)"
        var result: [CalendarHoliday] = []
        if let name = fixed[key] { result.append(CalendarHoliday(name: name, country: "GLOBAL", kind: "culture")) }
        if let name = chinese[key] { result.append(CalendarHoliday(name: name, country: "CN", kind: "culture")) }
        for (m, weekday, ordinal, name) in [(5, 7, 2, "母亲节"), (6, 7, 3, "父亲节")] {
            if let occurrence = weekdayDate(year: year, month: m, weekday: weekday, ordinal: ordinal, calendar: calendar), calendar.isDate(date, inSameDayAs: occurrence) {
                result.append(CalendarHoliday(name: name, country: "GLOBAL", kind: "culture"))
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
