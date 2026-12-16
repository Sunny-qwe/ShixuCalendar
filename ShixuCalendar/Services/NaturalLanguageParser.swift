import Foundation

struct ParsedEvent {
    var title: String
    var startAt: Date
    var endAt: Date
    var isAllDay: Bool
    var recurrence: String
    var reminderMinutes: [Int]
    var priority: Int
    var isTask: Bool
    var recurrenceWeekdays: [Int] = []
    var warnings: [String] = []
}

/// Deterministic Chinese date extraction. This never sends calendar data to a
/// network service, and callers must show an editable preview before saving.
enum NaturalLanguageParser {
    static func parse(_ text: String, relativeTo now: Date = Date(), calendar: Calendar = .current) -> ParsedEvent {
        var title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var day = calendar.startOfDay(for: now)
        var hour = 9
        var minute = 0
        var allDay = text.contains("全天")
        var recurrence = "none"
        var reminders = [15]
        let task = text.contains("之前完成") || text.contains("截止") || text.hasPrefix("待办") || text.contains("优先级")
        var priority = 1
        var weekdays: [Int] = []
        var warnings: [String] = []
        if text.contains("紧急") { priority = 3 }
        else if text.contains("优先级高") || text.contains("高优先级") { priority = 2 }
        else if text.contains("优先级低") || text.contains("低优先级") { priority = 0 }

        func strip(_ value: String) { title = title.replacingOccurrences(of: value, with: "") }
        if let match = first("提前([零〇一二两三四五六七八九十百0-9]+)(分钟|小时|天)", in: text), let amount = number(match[1]) {
            let multiplier = match[2] == "小时" ? 60 : (match[2] == "天" ? 1440 : 1)
            reminders = [amount * multiplier]; strip(match[0]); strip("提醒")
        } else if text.contains("准时提醒") { reminders = [0]; strip("准时提醒") }
        else if text.contains("不提醒") { reminders = []; strip("不提醒") }

        if let match = first("(?:(\\d{4})\\s*年\\s*)?(\\d{1,2})\\s*月\\s*(\\d{1,2})\\s*[日号]?", in: text), let month = Int(match[2]), let date = Int(match[3]) {
            let year = Int(match[1]) ?? calendar.component(.year, from: now)
            if let candidate = validDate(year: year, month: month, day: date, calendar: calendar) {
                day = candidate
                if match[1].isEmpty && candidate < calendar.startOfDay(for: now) {
                    day = validDate(year: year + 1, month: month, day: date, calendar: calendar) ?? candidate
                }
                strip(match[0])
            } else { warnings.append("输入的日期不存在，请修改。") }
        } else if let match = first("(\\d{4})-(\\d{1,2})-(\\d{1,2})", in: text), let year = Int(match[1]), let month = Int(match[2]), let date = Int(match[3]) {
            if let candidate = validDate(year: year, month: month, day: date, calendar: calendar) { day = candidate; strip(match[0]) }
            else { warnings.append("输入的日期不存在，请修改。") }
        } else if text.contains("大后天") { day = calendar.date(byAdding: .day, value: 3, to: day) ?? day; strip("大后天") }
        else if text.contains("后天") { day = calendar.date(byAdding: .day, value: 2, to: day) ?? day; strip("后天") }
        else if text.contains("明天") { day = calendar.date(byAdding: .day, value: 1, to: day) ?? day; strip("明天") }
        else if text.contains("今天") { strip("今天") }

        let days = ["日": 1, "天": 1, "一": 2, "二": 3, "三": 4, "四": 5, "五": 6, "六": 7]
        if text.contains("每周一到周五") || text.contains("每周一至周五") || text.contains("每个工作日") || text.contains("每工作日") {
            recurrence = "workdays"; weekdays = [2,3,4,5,6]
            ["每周一到周五", "每周一至周五", "每个工作日", "每工作日"].forEach(strip)
        } else if let match = first("每(?:周|星期)([一二三四五六日天](?:[、,，和][一二三四五六日天])*)", in: text) {
            recurrence = "weekly"
            weekdays = match[1].compactMap { days[String($0)] }
            if let requested = weekdays.first {
                let offset = (requested - calendar.component(.weekday, from: day) + 7) % 7
                day = calendar.date(byAdding: .day, value: offset, to: day) ?? day
            }
            strip(match[0])
        } else if let match = first("(下下|下|本|这)?(?:周|星期)([一二三四五六日天])", in: text), let requested = days[match[2]] {
            var cal = calendar; cal.firstWeekday = 2
            let currentWeek = CalendarEngine.weekDays(containing: now, calendar: cal)
            let monday = currentWeek.first ?? day
            let weeks = match[1] == "下下" ? 2 : (match[1] == "下" ? 1 : 0)
            var offset = weeks * 7 + (requested - 2 + 7) % 7
            let candidate = cal.date(byAdding: .day, value: offset, to: monday) ?? day
            if match[1].isEmpty && candidate < calendar.startOfDay(for: now) { offset += 7 }
            day = cal.date(byAdding: .day, value: offset, to: monday) ?? day; strip(match[0])
        }
        if text.contains("每天") || text.contains("每日") { recurrence = "daily"; strip("每天"); strip("每日") }
        if text.contains("每月") { recurrence = "monthly"; strip("每月") }
        if text.contains("每年") { recurrence = "yearly"; strip("每年") }
        if recurrence == "workdays" {
            while calendar.isDateInWeekend(day) { day = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400) }
        }

        let numbers = "[零〇一二两三四五六七八九十百0-9]+"
        if let match = first("(凌晨|早上|上午|中午|下午|傍晚|晚上)?\\s*(" + numbers + ")[点时](半|一刻|三刻|" + numbers + "分?)?", in: title), let parsedHour = number(match[2]) {
            hour = parsedHour
            switch match[3] { case "半": minute = 30; case "一刻": minute = 15; case "三刻": minute = 45; default: minute = number(match[3].replacingOccurrences(of: "分", with: "")) ?? 0 }
            if ["下午","傍晚","晚上"].contains(match[1]) && hour < 12 { hour += 12 }
            if match[1] == "中午" && hour < 11 { hour += 12 }
            if match[1] == "凌晨" && hour == 12 { hour = 0 }
            if hour > 23 || minute > 59 { warnings.append("时间超出范围，已使用默认 09:00，请修改。"); hour = 9; minute = 0 }
            strip(match[0])
        } else if let match = first("(?<![0-9])(\\d{1,2})[:：](\\d{2})(?![0-9])", in: title), let h = Int(match[1]), let m = Int(match[2]), h < 24, m < 60 {
            hour = h; minute = m; strip(match[0])
        } else if !allDay {
            if task { hour = 18 }
            else if text.contains("下午") { hour = 14; strip("下午") }
            else if text.contains("晚上") { hour = 19; strip("晚上") }
            else if text.contains("早上") { hour = 8; strip("早上") }
            warnings.append("没有识别到具体时间，已填入默认时间，请确认。")
        }
        if task && !text.contains("点") && first("[0-9][:：][0-9]", in: text) == nil { hour = 18 }
        if text.contains("全天") { allDay = true; strip("全天") }
        var duration = 60
        if let match = first("持续(" + numbers + ")(分钟|小时)", in: title), let amount = number(match[1]) { duration = amount * (match[2] == "小时" ? 60 : 1); strip(match[0]) }
        ["优先级高", "优先级低", "高优先级", "低优先级", "优先级中", "待办：", "待办", "之前", "截止"].forEach(strip)
        title = title.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。；;：:")))
        if title.hasPrefix("安排") { title = String(title.dropFirst(2)) }
        if title.isEmpty { title = task ? "新待办" : "新日程" }
        let start = allDay ? day : calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        let end = allDay ? (calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)) : start.addingTimeInterval(Double(max(1, duration)) * 60)
        return ParsedEvent(title: title, startAt: start, endAt: end, isAllDay: allDay, recurrence: recurrence, reminderMinutes: reminders, priority: priority, isTask: task, recurrenceWeekdays: weekdays, warnings: warnings)
    }

    private static func validDate(year: Int, month: Int, day: Int, calendar: Calendar) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day), (1...9999).contains(year), let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        return check.year == year && check.month == month && check.day == day ? date : nil
    }
    private static func first(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { index in guard let range = Range(match.range(at: index), in: text) else { return "" }; return String(text[range]) }
    }
    private static func number(_ text: String) -> Int? {
        if let value = Int(text) { return value }
        let digits: [Character: Int] = ["零":0,"〇":0,"一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9]
        guard !text.isEmpty else { return nil }
        var total = 0; var digit = 0
        for char in text {
            if let value = digits[char] { digit = value }
            else if char == "十" { total += max(1, digit) * 10; digit = 0 }
            else if char == "百" { total += max(1, digit) * 100; digit = 0 }
            else { return nil }
        }
        return total + digit
    }
}
