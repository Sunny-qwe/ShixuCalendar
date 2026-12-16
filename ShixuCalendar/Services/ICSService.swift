import Foundation
import SwiftData

enum ICSImportError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let reason) = self { return "无法导入日历：" + reason }; return nil }
}

enum ICSService {
    private static let weekdayCodes = [1: "SU", 2: "MO", 3: "TU", 4: "WE", 5: "TH", 6: "FR", 7: "SA"]

    static func export(events: [CalendarEvent]) -> String {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Shixu//Calendar 1.0//ZH", "CALSCALE:GREGORIAN", "METHOD:PUBLISH"]
        for event in events.filter({ $0.deletedAt == nil }) {
            let identity = event.externalID.components(separatedBy: ";RECURRENCE-ID=")
            let uid = event.externalID.isEmpty ? event.id.uuidString + "@shixu.local" : identity[0]
            lines += ["BEGIN:VEVENT", "UID:" + escape(uid), "DTSTAMP:" + utc(event.updatedAt), "CREATED:" + utc(event.createdAt), "LAST-MODIFIED:" + utc(event.updatedAt), "SUMMARY:" + escape(event.title)]
            if event.isAllDay {
                lines += ["DTSTART;VALUE=DATE:" + dateOnly(event.startAt, zone: event.timeZoneID), "DTEND;VALUE=DATE:" + dateOnly(event.endAt, zone: event.timeZoneID)]
            } else {
                let zone = TimeZone(identifier: event.timeZoneID)?.identifier ?? "UTC"
                lines += ["DTSTART;TZID=" + zone + ":" + local(event.startAt, zone: zone), "DTEND;TZID=" + zone + ":" + local(event.endAt, zone: zone)]
            }
            if identity.count > 1, let originalStart = try? parseDate(identity[1], parameters: [:], defaultZone: "UTC") {
                if event.isAllDay { lines.append("RECURRENCE-ID;VALUE=DATE:" + dateOnly(originalStart, zone: event.timeZoneID)) }
                else { lines.append("RECURRENCE-ID;TZID=" + (TimeZone(identifier: event.timeZoneID)?.identifier ?? "UTC") + ":" + local(originalStart, zone: event.timeZoneID)) }
            }
            if !event.notes.isEmpty { lines.append("DESCRIPTION:" + escape(event.notes)) }
            if !event.location.isEmpty { lines.append("LOCATION:" + escape(event.location)) }
            if !event.category.isEmpty { lines.append("CATEGORIES:" + escape(event.category)) }
            lines += ["X-SHIXU-COLOR:" + event.colorHex, "X-SHIXU-SYMBOL:" + escape(event.symbol), "X-SHIXU-TAGS:" + escape(event.tags), "X-SHIXU-TIMEZONE:" + event.timeZoneID, "CLASS:" + (event.privacy == "私密" ? "PRIVATE" : "PUBLIC"), "TRANSP:" + (event.availability == "空闲" ? "TRANSPARENT" : "OPAQUE"), "STATUS:" + (event.status == "cancelled" ? "CANCELLED" : "CONFIRMED")]
            if !event.participants.isEmpty { lines.append("X-SHIXU-PARTICIPANTS:" + escape(event.participants)) }
            if let rule = exportRule(event) { lines.append("RRULE:" + rule) }
            if !event.excludedDates.isEmpty {
                if event.isAllDay { lines.append("EXDATE;VALUE=DATE:" + event.excludedDates.map { dateOnly($0, zone: event.timeZoneID) }.joined(separator: ",")) }
                else { lines.append("EXDATE:" + event.excludedDates.map(utc).joined(separator: ",")) }
            }
            for offset in event.reminderMinutes.filter({ $0 >= 0 }).sorted() {
                lines += ["BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:" + escape(event.title), "TRIGGER:-PT\(offset)M", "END:VALARM"]
            }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    static func eventFile(_ event: CalendarEvent) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("时序-" + event.id.uuidString + ".ics")
        try export(events: [event]).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @MainActor @discardableResult static func importEvents(from text: String, into context: ModelContext, namespace: String? = nil, calendarID: UUID? = nil, replaceMissing: Bool = false) throws -> Int {
        if namespace != nil && (namespace?.isEmpty != false || calendarID == nil) { throw ICSImportError.invalid("订阅导入需要命名空间和所属日历。") }
        if replaceMissing && namespace == nil { throw ICSImportError.invalid("仅订阅日历可以替换缺失的日程。") }
        let parsed = try parse(text) // Parse everything before mutating persisted data.
        let existing = try context.fetch(FetchDescriptor<CalendarEvent>())
        let prefix = namespace.map { $0 + ":" } ?? ""
        let subscribedIDs = Set(try context.fetch(FetchDescriptor<CalendarFolder>()).filter { !$0.subscriptionURL.isEmpty }.map(\.id))
        let scoped = existing.filter { event in
            guard !event.externalID.isEmpty else { return false }
            if namespace != nil { return event.calendarID == calendarID && event.externalID.hasPrefix(prefix) }
            return event.calendarID.map { !subscribedIDs.contains($0) } ?? true
        }
        let keys = parsed.map { prefix + $0.uid + ($0.recurrenceID.map { ";RECURRENCE-ID=" + utc($0) } ?? "") }
        guard Set(keys).count == keys.count else { throw ICSImportError.invalid("文件含有重复的 UID 和重复实例标识。") }
        var lookup = Dictionary(scoped.map { ($0.externalID, $0) }, uniquingKeysWith: { first, _ in first })
        var imported: [CalendarEvent] = []
        for (index, item) in parsed.enumerated() {
            let key = keys[index]
            let event = lookup[key] ?? CalendarEvent(title: item.title, startAt: item.start, endAt: item.end)
            let isNew = lookup[key] == nil
            event.externalID = key; event.title = item.title; event.startAt = item.start; event.endAt = item.end; event.isAllDay = item.allDay; event.timeZoneID = item.zone; event.notes = item.notes; event.location = item.location; event.category = item.category; event.colorHex = item.color; event.symbol = item.symbol; event.tags = item.tags; event.participants = item.participants; event.privacy = item.privacy; event.availability = item.availability; event.status = item.status; event.recurrence = item.rule.frequency; event.recurrenceInterval = item.rule.interval; event.recurrenceWeekdays = item.rule.weekdays; event.recurrenceMonthOrdinal = item.rule.ordinal; event.recurrenceCount = item.rule.count; event.recurrenceEnd = item.rule.until; event.excludedDates = item.exclusions; event.reminderMinutes = item.reminders; event.updatedAt = Date(); event.deletedAt = nil
            event.seriesID = nil
            if let calendarID { event.calendarID = calendarID }
            if isNew { context.insert(event) }
            lookup[key] = event; imported.append(event)
        }
        for item in parsed {
            if let recurrenceID = item.recurrenceID, let original = lookup[prefix + item.uid], let override = lookup[prefix + item.uid + ";RECURRENCE-ID=" + utc(recurrenceID)] {
                if !original.excludedDates.contains(recurrenceID) { original.excludedDates.append(recurrenceID) }
                override.seriesID = original.id
            }
        }
        if replaceMissing {
            let received = Set(keys)
            for event in scoped where !received.contains(event.externalID) { event.deletedAt = .now; event.updatedAt = .now }
        }
        do { try context.save() } catch { context.rollback(); throw error }
        return imported.count
    }

    private struct Rule {
        var frequency = "none"
        var interval = 1
        var weekdays: [Int] = []
        var ordinal = 0
        var count = 0
        var until: Date?
    }
    private struct Imported {
        var uid: String
        var title: String
        var start: Date
        var end: Date
        var allDay: Bool
        var zone: String
        var notes = ""
        var location = ""
        var category = "生活"
        var color = "3978FF"
        var symbol = "calendar"
        var tags = ""
        var participants = ""
        var privacy = "私密"
        var availability = "忙碌"
        var status = "scheduled"
        var rule = Rule()
        var exclusions: [Date] = []
        var reminders: [Int] = []
        var recurrenceID: Date?
    }
    private struct Property {
        var name: String
        var parameters: [String: String]
        var value: String
    }

    private static func parse(_ text: String) throws -> [Imported] {
        guard text.utf8.count <= 20_000_000 else { throw ICSImportError.invalid("文件超过 20 MB。") }
        let content = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let physical = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var lines: [String] = []
        for line in physical {
            if line.hasPrefix(" ") || line.hasPrefix("\t") {
                guard !lines.isEmpty else { throw ICSImportError.invalid("折行缺少上一行。") }
                lines[lines.count - 1] += String(line.dropFirst())
            } else if !line.isEmpty { lines.append(line.trimmingCharacters(in: .newlines)) }
        }
        guard lines.first?.uppercased() == "BEGIN:VCALENDAR", lines.last?.uppercased() == "END:VCALENDAR" else { throw ICSImportError.invalid("缺少 VCALENDAR 容器。") }
        guard lines.contains(where: { $0.uppercased() == "VERSION:2.0" }) else { throw ICSImportError.invalid("仅支持 iCalendar 2.0。") }
        var events: [Imported] = []
        var properties: [Property]?
        var inAlarm = false
        var alarmProperties: [Property] = []
        var alarms: [[Property]] = []
        for line in lines {
            let upper = line.uppercased()
            if upper == "BEGIN:VEVENT" {
                guard properties == nil else { throw ICSImportError.invalid("事件不能嵌套。") }
                properties = []; alarms = []; continue
            }
            if upper == "END:VEVENT" {
                guard let eventProperties = properties, !inAlarm else { throw ICSImportError.invalid("事件或提醒没有正确结束。") }
                events.append(try parseEvent(eventProperties, alarms: alarms))
                properties = nil
            } else if upper == "BEGIN:VALARM", properties != nil {
                guard !inAlarm else { throw ICSImportError.invalid("提醒不能嵌套。") }
                inAlarm = true; alarmProperties = []; continue
            } else if upper == "END:VALARM", properties != nil {
                guard inAlarm else { throw ICSImportError.invalid("提醒结构错误。") }
                alarms.append(alarmProperties); inAlarm = false; continue
            } else if properties != nil {
                if upper.hasPrefix("BEGIN:") || upper.hasPrefix("END:") { throw ICSImportError.invalid("事件内含不支持的组件。") }
                let p = try property(line)
                if inAlarm { alarmProperties.append(p) } else { properties?.append(p) }
                continue
            }
        }
        guard properties == nil else { throw ICSImportError.invalid("事件未结束。") }
        return events
    }

    private static func parseEvent(_ properties: [Property], alarms: [[Property]]) throws -> Imported {
        func one(_ name: String) -> Property? { properties.first { $0.name == name } }
        guard let startProp = one("DTSTART") else { throw ICSImportError.invalid("事件缺少 DTSTART。") }
        let zone = startProp.value.hasSuffix("Z") ? "UTC" : (startProp.parameters["TZID"] ?? one("X-SHIXU-TIMEZONE")?.value ?? TimeZone.current.identifier)
        let start = try parseDate(startProp.value, parameters: startProp.parameters, defaultZone: zone)
        let allDay = startProp.parameters["VALUE"]?.uppercased() == "DATE" || startProp.value.count == 8
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: zone) ?? .current
        let end: Date
        if let endProp = one("DTEND") { end = try parseDate(endProp.value, parameters: endProp.parameters, defaultZone: zone) }
        else if let duration = one("DURATION") {
            let seconds = try durationSeconds(duration.value)
            guard seconds > 0 else { throw ICSImportError.invalid("DURATION 必须大于零。") }
            if allDay { end = cal.date(byAdding: .day, value: max(1, Int(seconds / 86400)), to: start) ?? start.addingTimeInterval(seconds) }
            else { end = start.addingTimeInterval(seconds) }
        } else { end = allDay ? (cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)) : start.addingTimeInterval(3600) }
        guard end > start else { throw ICSImportError.invalid("事件结束时间必须晚于开始时间。") }
        guard let uid = one("UID")?.value, !uid.isEmpty else { throw ICSImportError.invalid("事件缺少 UID。") }
        var result = Imported(uid: unescape(uid), title: unescape(one("SUMMARY")?.value ?? "未命名日程"), start: start, end: end, allDay: allDay, zone: zone)
        result.notes = unescape(one("DESCRIPTION")?.value ?? ""); result.location = unescape(one("LOCATION")?.value ?? ""); result.category = unescape(one("CATEGORIES")?.value ?? "生活")
        let color = one("X-SHIXU-COLOR")?.value ?? "3978FF"
        result.color = color.range(of: "^[0-9a-fA-F]{6}$", options: .regularExpression) != nil ? color : "3978FF"
        result.symbol = unescape(one("X-SHIXU-SYMBOL")?.value ?? "calendar"); result.tags = unescape(one("X-SHIXU-TAGS")?.value ?? ""); result.participants = unescape(one("X-SHIXU-PARTICIPANTS")?.value ?? "")
        result.privacy = one("CLASS")?.value.uppercased() == "PUBLIC" ? "公开" : "私密"
        result.availability = one("TRANSP")?.value.uppercased() == "TRANSPARENT" ? "空闲" : "忙碌"
        result.status = one("STATUS")?.value.uppercased() == "CANCELLED" ? "cancelled" : "scheduled"
        if let rule = one("RRULE") { result.rule = try parseRule(rule.value, start: start, zone: zone) }
        if one("RDATE") != nil { throw ICSImportError.invalid("此文件包含额外重复日期 RDATE，请先在原日历拆分为独立日程。") }
        for p in properties.filter({ $0.name == "EXDATE" }) {
            result.exclusions += try p.value.split(separator: ",").map { try parseDate(String($0), parameters: p.parameters, defaultZone: zone) }
        }
        if let rid = one("RECURRENCE-ID") {
            guard rid.parameters["RANGE"] == nil else { throw ICSImportError.invalid("暂不支持 THISANDFUTURE 系列修改，请导出为独立事件。") }
            result.recurrenceID = try parseDate(rid.value, parameters: rid.parameters, defaultZone: zone)
        }
        for alarm in alarms {
            guard let trigger = alarm.first(where: { $0.name == "TRIGGER" }) else { continue }
            guard trigger.parameters["VALUE"]?.uppercased() != "DATE-TIME", trigger.parameters["RELATED"]?.uppercased() != "END" else { throw ICSImportError.invalid("提醒必须相对于事件开始时间。") }
            let seconds = try durationSeconds(trigger.value)
            guard seconds <= 0 else { throw ICSImportError.invalid("暂不支持事件开始后的提醒。") }
            result.reminders.append(Int(abs(seconds) / 60))
        }
        result.reminders = Array(Set(result.reminders)).sorted()
        return result
    }

    private static func parseRule(_ text: String, start: Date, zone: String) throws -> Rule {
        var values: [String: String] = [:]
        for part in text.uppercased().split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2, values[pair[0]] == nil else { throw ICSImportError.invalid("重复规则格式错误。") }
            values[pair[0]] = pair[1]
        }
        let supported: Set<String> = ["FREQ", "INTERVAL", "COUNT", "UNTIL", "BYDAY", "WKST", "BYMONTHDAY", "BYMONTH"]
        if let unsupported = values.keys.first(where: { !supported.contains($0) }) { throw ICSImportError.invalid("不支持的重复字段 \(unsupported)。") }
        let types = ["DAILY": "daily", "WEEKLY": "weekly", "MONTHLY": "monthly", "YEARLY": "yearly"]
        guard let frequency = values["FREQ"].flatMap({ types[$0] }) else { throw ICSImportError.invalid("仅支持按天、周、月、年的重复规则。") }
        var rule = Rule(); rule.frequency = frequency
        if let interval = values["INTERVAL"] { guard let n = Int(interval), n > 0, n <= 9999 else { throw ICSImportError.invalid("重复间隔无效。") }; rule.interval = n }
        if let count = values["COUNT"] { guard let n = Int(count), n > 0 else { throw ICSImportError.invalid("重复次数无效。") }; rule.count = n }
        if let until = values["UNTIL"] {
            let value = try parseDate(until, parameters: [:], defaultZone: zone)
            if until.count == 8 {
                var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: zone) ?? .current
                rule.until = (cal.date(byAdding: .day, value: 1, to: value) ?? value.addingTimeInterval(86400)).addingTimeInterval(-1)
            } else { rule.until = value }
        }
        guard !(rule.count > 0 && rule.until != nil) else { throw ICSImportError.invalid("COUNT 和 UNTIL 不能同时设置。") }
        if let wkst = values["WKST"], wkst != "MO" { throw ICSImportError.invalid("当前仅支持周一为重复周期起点的 WKST。") }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: zone) ?? .current
        if let monthDay = values["BYMONTHDAY"] {
            guard frequency == "monthly" || (frequency == "yearly" && values["BYMONTH"] != nil), monthDay == String(calendar.component(.day, from: start)) else { throw ICSImportError.invalid("仅支持与开始日相同的每月日期规则。") }
        }
        if let month = values["BYMONTH"] {
            guard frequency == "yearly", month == String(calendar.component(.month, from: start)) else { throw ICSImportError.invalid("仅支持与开始月份相同的年度规则。") }
        }
        if let byday = values["BYDAY"] {
            let parts = byday.split(separator: ",").map(String.init)
            for part in parts {
                let code = String(part.suffix(2))
                guard let day = weekdayCodes.first(where: { $0.value == code })?.key else { throw ICSImportError.invalid("重复星期无效。") }
                let prefix = String(part.dropLast(2))
                if !prefix.isEmpty {
                    guard frequency == "monthly", parts.count == 1, let ordinal = Int(prefix), ordinal != 0, abs(ordinal) <= 5 else { throw ICSImportError.invalid("仅支持每月单个第 N 星期的重复规则。") }
                    rule.ordinal = ordinal
                }
                rule.weekdays.append(day)
            }
            if frequency == "daily" && Set(rule.weekdays) == Set([2,3,4,5,6]) { rule.frequency = "workdays" }
            else if frequency != "weekly" && !(frequency == "monthly" && rule.ordinal != 0) { throw ICSImportError.invalid("此 BYDAY 组合暂不支持。") }
        }
        return rule
    }

    private static func exportRule(_ event: CalendarEvent) -> String? {
        let names = ["daily": "DAILY", "workdays": "DAILY", "weekly": "WEEKLY", "custom": "WEEKLY", "monthly": "MONTHLY", "yearly": "YEARLY"]
        guard let frequency = names[event.recurrence] else { return nil }
        var parts = ["FREQ=" + frequency, "INTERVAL=\(max(1, event.recurrenceInterval))", "WKST=MO"]
        if event.recurrence == "workdays" { parts.append("BYDAY=MO,TU,WE,TH,FR") }
        else if event.recurrence == "weekly" || event.recurrence == "custom" {
            if !event.recurrenceWeekdays.isEmpty { parts.append("BYDAY=" + event.recurrenceWeekdays.compactMap { weekdayCodes[$0] }.joined(separator: ",")) }
        } else if event.recurrence == "monthly", event.recurrenceMonthOrdinal != 0 {
            var calendar = Calendar.current; calendar.timeZone = TimeZone(identifier: event.timeZoneID) ?? .current
            let day = event.recurrenceWeekdays.first ?? calendar.component(.weekday, from: event.startAt)
            parts.append("BYDAY=\(event.recurrenceMonthOrdinal)" + (weekdayCodes[day] ?? "MO"))
        }
        if event.recurrenceCount > 0 { parts.append("COUNT=\(event.recurrenceCount)") }
        else if let end = event.recurrenceEnd {
            parts.append("UNTIL=" + (event.isAllDay ? dateOnly(end, zone: event.timeZoneID) : utc(end)))
        }
        return parts.joined(separator: ";")
    }

    private static func property(_ line: String) throws -> Property {
        var inQuotes = false
        var colon: String.Index?
        for i in line.indices { if line[i] == "\"" { inQuotes.toggle() }; if line[i] == ":" && !inQuotes { colon = i; break } }
        guard let colon else { throw ICSImportError.invalid("属性缺少冒号。") }
        let left = String(line[..<colon]).split(separator: ";").map(String.init)
        guard let name = left.first, !name.isEmpty else { throw ICSImportError.invalid("空属性名。") }
        var parameters: [String: String] = [:]
        for p in left.dropFirst() {
            let pair = p.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { parameters[pair[0].uppercased()] = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        return Property(name: name.uppercased(), parameters: parameters, value: String(line[line.index(after: colon)...]))
    }

    private static func parseDate(_ text: String, parameters: [String: String], defaultZone: String) throws -> Date {
        let isDate = parameters["VALUE"]?.uppercased() == "DATE" || text.count == 8
        let isUTC = text.hasSuffix("Z")
        let zone = isUTC ? TimeZone(secondsFromGMT: 0)! : (TimeZone(identifier: parameters["TZID"] ?? defaultZone))
        guard let zone else { throw ICSImportError.invalid("未知时区 \(parameters["TZID"] ?? defaultZone)。") }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.calendar = Calendar(identifier: .gregorian); formatter.timeZone = zone; formatter.isLenient = false
        formatter.dateFormat = isDate ? "yyyyMMdd" : (isUTC ? "yyyyMMdd'T'HHmmss'Z'" : "yyyyMMdd'T'HHmmss")
        guard let date = formatter.date(from: text), formatter.string(from: date) == text else { throw ICSImportError.invalid("日期格式无效：" + text) }
        return date
    }

    private static func durationSeconds(_ value: String) throws -> Double {
        let pattern = "^([+-])?P(?:(\\d+)W)?(?:(\\d+)D)?(?:T(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?)?$"
        let regex = try NSRegularExpression(pattern: pattern)
        let ns = value as NSString
        guard let match = regex.firstMatch(in: value, range: NSRange(location: 0, length: ns.length)), match.range.length == ns.length, (2...6).contains(where: { match.range(at: $0).location != NSNotFound }) else { throw ICSImportError.invalid("提醒或持续时间格式无效。") }
        func number(_ i: Int) -> Double { let r = match.range(at: i); return r.location == NSNotFound ? 0 : Double(ns.substring(with: r)) ?? 0 }
        let seconds = number(2) * 604800 + number(3) * 86400 + number(4) * 3600 + number(5) * 60 + number(6)
        return value.hasPrefix("-") ? -seconds : seconds
    }
    private static func utc(_ date: Date) -> String { formatted(date, format: "yyyyMMdd'T'HHmmss'Z'", zone: "UTC") }
    private static func local(_ date: Date, zone: String) -> String { formatted(date, format: "yyyyMMdd'T'HHmmss", zone: zone) }
    private static func dateOnly(_ date: Date, zone: String) -> String { formatted(date, format: "yyyyMMdd", zone: zone) }
    private static func formatted(_ date: Date, format: String, zone: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = TimeZone(identifier: zone) ?? .current; f.dateFormat = format; return f.string(from: date)
    }
    private static func escape(_ value: String) -> String { value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,") }
    private static func unescape(_ value: String) -> String {
        var output = ""; var escaped = false
        for char in value { if escaped { output.append(char == "n" || char == "N" ? "\n" : char); escaped = false } else if char == "\\" { escaped = true } else { output.append(char) } }
        if escaped { output.append("\\") }; return output
    }
    private static func fold(_ line: String) -> String {
        var result = ""; var bytes = 0
        for char in line { let count = String(char).utf8.count; if bytes + count > 75 { result += "\r\n "; bytes = 1 }; result.append(char); bytes += count }
        return result
    }
}
