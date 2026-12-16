import Foundation

struct EventOccurrence: Identifiable {
    let event: CalendarEvent
    let start: Date
    let end: Date
    var id: String { event.id.uuidString + "-" + String(start.timeIntervalSince1970) }
}
struct EventLane { let index: Int; let count: Int }
enum CalendarMoveError: LocalizedError {
    case invalidDate
    var errorDescription: String? { "无法移动此日程：日期或时长超出可处理的范围。" }
}

enum CalendarEngine {
    /// Greedy interval partitioning uses a consistent width for an entire
    /// connected overlap group, including chains that overlap indirectly.
    static func lanes(for occurrences: [EventOccurrence]) -> [String: EventLane] {
        let sorted = occurrences.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        var result: [String: EventLane] = [:]
        var cluster: [EventOccurrence] = []
        var clusterEnd = Date.distantPast
        func flush() {
            var ends: [Date] = []; var assigned: [(String, Int)] = []
            for item in cluster {
                let lane = ends.firstIndex(where: { $0 <= item.start }) ?? ends.count
                if lane == ends.count { ends.append(item.end) } else { ends[lane] = item.end }
                assigned.append((item.id, lane))
            }
            for (id, lane) in assigned { result[id] = EventLane(index: lane, count: max(1, ends.count)) }
        }
        for item in sorted {
            if !cluster.isEmpty && item.start >= clusterEnd { flush(); cluster = [] }
            cluster.append(item); clusterEnd = cluster.count == 1 ? item.end : max(clusterEnd, item.end)
        }
        flush()
        return result
    }
    /// Ranges use an exclusive upper bound. An event ending at midnight does not
    /// leak into the following date. Recurrence uses the event's original time zone.
    static func occurrences(events: [CalendarEvent], from: Date, to: Date, calendar: Calendar = .current) -> [EventOccurrence] {
        guard from < to else { return [] }
        return events.filter { $0.deletedAt == nil && $0.status != "cancelled" }.flatMap { event -> [EventOccurrence] in
            guard event.endAt > event.startAt else { return [] }
            if event.recurrence == "none" || event.recurrence.isEmpty {
                guard event.startAt < to, event.endAt > from else { return [] }
                return [EventOccurrence(event: event, start: event.startAt, end: event.endAt)]
            }
            var ruleCalendar = calendar
            ruleCalendar.timeZone = TimeZone(identifier: event.timeZoneID) ?? calendar.timeZone
            ruleCalendar.firstWeekday = 2 // Recurrence periods remain stable when the UI week-start setting changes.
            let origin = ruleCalendar.startOfDay(for: event.startAt)
            let duration = max(1, event.endAt.timeIntervalSince(event.startAt))
            let lookback = Int(ceil(duration / 86400)) + 2
            let earliest = ruleCalendar.date(byAdding: .day, value: -lookback, to: ruleCalendar.startOfDay(for: from)) ?? from
            // COUNT includes excluded instances, per RFC 5545. Only count-limited
            // rules need to walk from DTSTART; other rules jump to the visible range.
            var day = event.recurrenceCount > 0 ? origin : max(origin, earliest)
            let stop = min(to, event.recurrenceEnd.map { ruleCalendar.date(byAdding: .day, value: 1, to: ruleCalendar.startOfDay(for: $0)) ?? $0 } ?? to)
            let clock = ruleCalendar.dateComponents([.hour, .minute, .second], from: event.startAt)
            var generated = 0
            var result: [EventOccurrence] = []
            while day < stop {
                if matches(day: day, origin: origin, event: event, calendar: ruleCalendar) {
                    let start = event.isAllDay ? day : (ruleCalendar.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: clock.second ?? 0, of: day, matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .first, direction: .forward) ?? day)
                    if start >= event.startAt {
                        generated += 1
                        if event.recurrenceCount > 0 && generated > event.recurrenceCount { break }
                        let excluded = event.excludedDates.contains { ruleCalendar.isDate($0, inSameDayAs: start) }
                        let end = occurrenceEnd(event: event, start: start, calendar: ruleCalendar)
                        let withinEnd = event.recurrenceEnd.map { start <= $0 } ?? true
                        if !excluded && withinEnd && start < to && end > from {
                            result.append(EventOccurrence(event: event, start: start, end: end))
                        }
                    }
                }
                guard let next = ruleCalendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
                day = next
            }
            return result
        }.sorted { $0.start == $1.start ? $0.event.title < $1.event.title : $0.start < $1.start }
    }

    static func occurrenceEnd(event: CalendarEvent, start: Date, calendar: Calendar = .current) -> Date {
        if event.isAllDay {
            let days = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: event.startAt), to: calendar.startOfDay(for: event.endAt)).day ?? 1)
            return calendar.date(byAdding: .day, value: days, to: start) ?? start.addingTimeInterval(Double(days) * 86400)
        }
        return start.addingTimeInterval(max(1, event.endAt.timeIntervalSince(event.startAt)))
    }

    /// Translate the series by local calendar coordinates, rather than elapsed
    /// seconds. A one-day drag across DST remains one day at the same clock time.
    /// Linked exceptions keep their relative edits and duration and move with the
    /// series. Moving an independent exception only changes that record.
    static func moveSeries(_ event: CalendarEvent, occurrenceStart: Date, to target: Date, events: [CalendarEvent]) throws {
        var neutral = Calendar(identifier: .gregorian); neutral.timeZone = TimeZone(secondsFromGMT: 0)!
        func localCalendar(for item: CalendarEvent) -> Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: item.timeZoneID) ?? .current
            return calendar
        }
        let masterCalendar = localCalendar(for: event)
        let fields: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second, .nanosecond]
        func wallDate(_ date: Date, calendar: Calendar) throws -> Date {
            guard let result = neutral.date(from: calendar.dateComponents(fields, from: date)) else { throw CalendarMoveError.invalidDate }
            return result
        }
        let displacement: TimeInterval
        if event.isAllDay {
            let count = masterCalendar.dateComponents([.day], from: masterCalendar.startOfDay(for: occurrenceStart), to: masterCalendar.startOfDay(for: target)).day ?? 0
            displacement = Double(count) * 86400
        } else { displacement = try wallDate(target, calendar: masterCalendar).timeIntervalSince(wallDate(occurrenceStart, calendar: masterCalendar)) }
        guard displacement != 0 else { return }
        func shifted(_ date: Date, calendar: Calendar) throws -> Date {
            let moved = try wallDate(date, calendar: calendar).addingTimeInterval(displacement)
            let parts = neutral.dateComponents(fields, from: moved)
            let dayParts = DateComponents(year: parts.year, month: parts.month, day: parts.day)
            guard let day = calendar.date(from: dayParts), let result = calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: parts.second ?? 0, of: day, matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .first, direction: .forward) else { throw CalendarMoveError.invalidDate }
            return result.addingTimeInterval(Double(parts.nanosecond ?? 0) / 1_000_000_000)
        }
        let recurrenceFormatter = DateFormatter()
        recurrenceFormatter.calendar = neutral; recurrenceFormatter.locale = Locale(identifier: "en_US_POSIX"); recurrenceFormatter.timeZone = neutral.timeZone; recurrenceFormatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"; recurrenceFormatter.isLenient = false
        struct Change {
            var item: CalendarEvent
            var start: Date
            var end: Date
            var exclusions: [Date]
            var until: Date?
            var externalID: String
            var weekdays: [Int]
        }
        let movesWholeSeries = event.recurrence != "none" && !event.recurrence.isEmpty
        var seen: Set<UUID> = []
        let linked = ([event] + (movesWholeSeries ? events.filter { $0.seriesID == event.id && $0.id != event.id } : [])).filter { seen.insert($0.id).inserted }
        var changes: [Change] = []
        for item in linked {
            guard item.endAt > item.startAt else { throw CalendarMoveError.invalidDate }
            let calendar = localCalendar(for: item)
            let start = try shifted(item.startAt, calendar: calendar)
            let end = occurrenceEnd(event: item, start: start, calendar: calendar)
            guard end > start else { throw CalendarMoveError.invalidDate }
            let exclusions = try item.excludedDates.map { try shifted($0, calendar: calendar) }
            let until = try item.recurrenceEnd.map { try shifted($0, calendar: calendar) }
            var externalID = item.externalID
            if item.id != event.id, let marker = externalID.range(of: ";RECURRENCE-ID=", options: .backwards), let original = recurrenceFormatter.date(from: String(externalID[marker.upperBound...])) {
                externalID = String(externalID[..<marker.upperBound]) + recurrenceFormatter.string(from: try shifted(original, calendar: masterCalendar))
            }
            var weekdays = item.recurrenceWeekdays
            if item.recurrence == "weekly" || item.recurrence == "custom" || (item.recurrence == "monthly" && item.recurrenceMonthOrdinal != 0) {
                let dayShift = calendar.dateComponents([.day], from: calendar.startOfDay(for: item.startAt), to: calendar.startOfDay(for: start)).day ?? 0
                weekdays = weekdays.map { ((($0 - 1 + dayShift) % 7) + 7) % 7 + 1 }
            }
            changes.append(Change(item: item, start: start, end: end, exclusions: exclusions, until: until, externalID: externalID, weekdays: weekdays))
        }
        // Prepare every date before touching models so an invalid linked record
        // cannot leave a partially moved series in an unsaved context.
        let updatedAt = Date()
        for change in changes {
            change.item.startAt = change.start; change.item.endAt = change.end; change.item.excludedDates = change.exclusions; change.item.recurrenceEnd = change.until; change.item.externalID = change.externalID; change.item.recurrenceWeekdays = change.weekdays; change.item.updatedAt = updatedAt
        }
    }

    private static func matches(day: Date, origin: Date, event: CalendarEvent, calendar: Calendar) -> Bool {
        if calendar.isDate(day, inSameDayAs: origin) { return true }
        let interval = max(1, event.recurrenceInterval)
        let days = calendar.dateComponents([.day], from: origin, to: day).day ?? -1
        guard days >= 0 else { return false }
        let weekday = calendar.component(.weekday, from: day)
        switch event.recurrence {
        case "daily": return days % interval == 0
        case "workdays": return days % interval == 0 && (2...6).contains(weekday)
        case "weekly", "custom":
            let weekdays = event.recurrenceWeekdays.isEmpty ? [calendar.component(.weekday, from: origin)] : event.recurrenceWeekdays
            let originWeek = calendar.dateInterval(of: .weekOfYear, for: origin)?.start ?? origin
            let dayWeek = calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day
            let weeks = (calendar.dateComponents([.day], from: originWeek, to: dayWeek).day ?? 0) / 7
            return weeks % interval == 0 && weekdays.contains(weekday)
        case "monthly":
            let a = calendar.dateComponents([.year, .month, .day], from: origin)
            let b = calendar.dateComponents([.year, .month, .day], from: day)
            let months = ((b.year ?? 0) - (a.year ?? 0)) * 12 + ((b.month ?? 1) - (a.month ?? 1))
            guard months % interval == 0 else { return false }
            if event.recurrenceMonthOrdinal != 0 {
                let requestedDay = event.recurrenceWeekdays.first ?? calendar.component(.weekday, from: origin)
                guard weekday == requestedDay else { return false }
                let ordinal = event.recurrenceMonthOrdinal
                if ordinal > 0 { return ((b.day ?? 1) - 1) / 7 + 1 == ordinal }
                guard let range = calendar.range(of: .day, in: .month, for: day) else { return false }
                return (range.count - (b.day ?? 1)) / 7 + 1 == -ordinal
            }
            return a.day == b.day
        case "yearly":
            let a = calendar.dateComponents([.year, .month, .day], from: origin)
            let b = calendar.dateComponents([.year, .month, .day], from: day)
            return ((b.year ?? 0) - (a.year ?? 0)) % interval == 0 && a.month == b.month && a.day == b.day
        default: return false
        }
    }

    static func conflicts(for event: CalendarEvent, events: [CalendarEvent], calendar: Calendar = .current) -> [EventOccurrence] {
        guard event.availability != "空闲", event.status != "cancelled" else { return [] }
        // The form checks the next 90 days, with an explicit range rather than
        // attempting to expand an unbounded repeated series.
        let end = event.recurrence == "none" ? event.endAt : (calendar.date(byAdding: .day, value: 90, to: event.startAt) ?? event.endAt)
        let own = occurrences(events: [event], from: event.startAt, to: end, calendar: calendar)
        let others = occurrences(events: events.filter { $0.id != event.id && $0.availability != "空闲" }, from: event.startAt, to: end, calendar: calendar)
        return others.filter { other in own.contains { $0.start < other.end && $0.end > other.start } }
    }

    static func monthDays(containing date: Date, calendar: Calendar = .current) -> [Date] {
        guard let month = calendar.dateInterval(of: .month, for: date) else { return [] }
        let offset = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: -offset, to: month.start), let range = calendar.range(of: .day, in: .month, for: date) else { return [] }
        let count = ((range.count + offset + 6) / 7) * 7
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    static func weekDays(containing date: Date, calendar: Calendar = .current) -> [Date] {
        let day = calendar.startOfDay(for: date)
        let offset = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: -offset, to: day) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    static func lunarText(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .chinese)
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "d"
        let calendar = Calendar(identifier: .chinese)
        let parts = calendar.dateComponents([.month, .day], from: date)
        let festivals: [String: String] = ["1-1": "春节", "1-15": "元宵", "5-5": "端午", "7-7": "七夕", "8-15": "中秋", "9-9": "重阳", "12-8": "腊八"]
        if parts.isLeapMonth != true, let festival = festivals["\(parts.month ?? 0)-\(parts.day ?? 0)"] { return festival }
        let names = ["初一","初二","初三","初四","初五","初六","初七","初八","初九","初十","十一","十二","十三","十四","十五","十六","十七","十八","十九","二十","廿一","廿二","廿三","廿四","廿五","廿六","廿七","廿八","廿九","三十"]
        let day = parts.day ?? 1
        return names.indices.contains(day - 1) ? names[day - 1] : formatter.string(from: date)
    }

    static func recurrenceLabel(_ event: CalendarEvent) -> String {
        let labels = ["none": "不重复", "daily": "每天", "workdays": "每个工作日", "weekly": "每周", "monthly": "每月", "yearly": "每年", "custom": "自定义"]
        let label = labels[event.recurrence] ?? "不重复"
        return event.recurrenceInterval > 1 ? label + " · 间隔 \(event.recurrenceInterval)" : label
    }
}
