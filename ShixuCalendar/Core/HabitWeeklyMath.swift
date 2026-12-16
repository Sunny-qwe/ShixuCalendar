import Foundation

struct HabitWeekSummary: Identifiable {
    enum Exemption: Equatable { case none, beforeCreation, partialFirstWeek, paused }
    let start: Date
    let end: Date
    let value: Double
    let target: Double
    let exemption: Exemption
    let closed: Bool
    var id: Date { start }
    var eligible: Bool { exemption == .none }
    var completed: Bool { eligible && value >= target }
    var fraction: Double { min(1, max(0, value / max(1, target))) }
}

struct HabitWeekRate {
    let completed: Int
    let total: Int
    var fraction: Double? { total > 0 ? Double(completed) / Double(total) : nil }
}

extension HabitMath {
    static func weekInterval(containing day: Date, calendar: Calendar) -> DateInterval {
        let start = calendar.startOfDay(for: day)
        let weekday = calendar.component(.weekday, from: start)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        let first = calendar.date(byAdding: .day, value: -offset, to: start) ?? start
        return DateInterval(start: first, end: calendar.date(byAdding: .day, value: 7, to: first) ?? first.addingTimeInterval(7 * 86400))
    }
    /// Weekly goals count quantities, including multiple records on the same day.
    /// Reminder weekdays do not restrict which recorded quantities count.
    static func weeklyStatus(_ habit: Habit, on day: Date, entries: [HabitEntry], now: Date = Date(), calendar: Calendar) -> HabitWeekSummary {
        let week = weekInterval(containing: day, calendar: calendar)
        let createdDay = calendar.startOfDay(for: habit.createdAt)
        let firstCounted = max(week.start, createdDay)
        let value = entries.filter { $0.habitID == habit.id && $0.date >= firstCounted && $0.date < week.end && $0.date <= now && $0.value.isFinite && $0.value > 0 }.reduce(0) { $0 + $1.value }
        let exemption: HabitWeekSummary.Exemption
        if week.end <= createdDay { exemption = .beforeCreation }
        else if createdDay > week.start { exemption = .partialFirstWeek }
        else if weekHasPause(habit, interval: week, calendar: calendar) { exemption = .paused }
        else { exemption = .none }
        return HabitWeekSummary(start: week.start, end: week.end, value: value, target: Double(max(1, habit.weeklyTarget)), exemption: exemption, closed: week.end <= now)
    }
    static func weeklyValue(_ habit: Habit, on day: Date, entries: [HabitEntry], now: Date = Date(), calendar: Calendar) -> Double { weeklyStatus(habit, on: day, entries: entries, now: now, calendar: calendar).value }
    static func weekHasPause(_ habit: Habit, interval: DateInterval, calendar: Calendar) -> Bool {
        if habit.isPaused {
            let pausedStart = calendar.startOfDay(for: habit.pausedAt ?? habit.createdAt)
            if pausedStart < interval.end { return true }
        }
        for index in stride(from: 0, to: habit.pausedIntervals.count - habit.pausedIntervals.count % 2, by: 2) {
            let start = calendar.startOfDay(for: habit.pausedIntervals[index]), end = calendar.startOfDay(for: habit.pausedIntervals[index + 1])
            if end > start && start < interval.end && end > interval.start { return true }
        }
        return false
    }
    static func weeklySummaries(_ habit: Habit, weeks: Int, endingAt now: Date = Date(), entries: [HabitEntry], calendar: Calendar) -> [HabitWeekSummary] {
        let current = weekInterval(containing: now, calendar: calendar).start, count = max(0, min(weeks, 5200))
        return (0..<count).compactMap { index in
            guard let day = calendar.date(byAdding: .day, value: -7 * (count - index - 1), to: current) else { return nil }
            return weeklyStatus(habit, on: day, entries: entries, now: now, calendar: calendar)
        }
    }
    /// A week belongs to a reporting interval by its last local calendar date.
    /// Only fully elapsed, non-exempt weeks contribute to the denominator.
    static func weeklyRate(_ habit: Habit, from start: Date, to end: Date, now: Date = Date(), entries: [HabitEntry], calendar: Calendar) -> HabitWeekRate {
        guard end > start else { return HabitWeekRate(completed: 0, total: 0) }
        var weekStart = weekInterval(containing: start, calendar: calendar).start, completed = 0, total = 0
        for _ in 0..<5200 {
            guard weekStart < min(end, now) else { break }
            let summary = weeklyStatus(habit, on: weekStart, entries: entries, now: now, calendar: calendar)
            let lastDay = calendar.startOfDay(for: summary.end.addingTimeInterval(-1))
            if lastDay >= start && lastDay < end && summary.closed && summary.eligible { total += 1; if summary.completed { completed += 1 } }
            guard summary.end > weekStart else { break }; weekStart = summary.end
        }
        return HabitWeekRate(completed: completed, total: total)
    }
    static func weeklyStreak(_ habit: Habit, entries: [HabitEntry], now: Date = Date(), calendar: Calendar) -> Int {
        var start = weekInterval(containing: now, calendar: calendar).start, streak = 0
        let createdDay = calendar.startOfDay(for: habit.createdAt)
        for index in 0..<5200 {
            let summary = weeklyStatus(habit, on: start, entries: entries, now: now, calendar: calendar)
            if summary.end <= createdDay { break }
            if summary.eligible { if summary.completed { streak += 1 } else if index != 0 { break } }
            guard let previous = calendar.date(byAdding: .day, value: -7, to: start) else { break }; start = previous
        }
        return streak
    }
    static func longestWeeklyStreak(_ habit: Habit, entries: [HabitEntry], now: Date = Date(), calendar: Calendar) -> Int {
        var start = weekInterval(containing: habit.createdAt, calendar: calendar).start, current = 0, longest = 0
        for _ in 0..<5200 {
            guard start <= now else { break }
            let summary = weeklyStatus(habit, on: start, entries: entries, now: now, calendar: calendar)
            if summary.eligible { if summary.completed { current += 1; longest = max(longest, current) } else if summary.closed { current = 0 } }
            guard summary.end > start else { break }; start = summary.end
        }
        return longest
    }
}
