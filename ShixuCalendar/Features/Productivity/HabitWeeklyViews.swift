import SwiftUI

struct WeeklyHabitProgress: View {
    let habit: Habit
    let entries: [HabitEntry]
    var compact = false
    @EnvironmentObject private var settings: AppSettings
    private var cal: Calendar { settings.calendar }
    private var current: HabitWeekSummary { HabitMath.weeklyStatus(habit, on: Date(), entries: entries, calendar: cal) }
    private var monthRate: HabitWeekRate {
        let month = cal.dateInterval(of: .month, for: Date())!
        return HabitMath.weeklyRate(habit, from: month.start, to: month.end, entries: entries, calendar: cal)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("本周累计").font(.system(size: 12)).foregroundStyle(Palette.muted); Spacer(); Text("\(current.value.formatted()) / \(habit.weeklyTarget) \(habit.unit)").font(.system(size: compact ? 14 : 22, weight: .semibold)).foregroundStyle(Color(hex: habit.colorHex)) }
            ProgressView(value: current.fraction).tint(Color(hex: habit.colorHex)).accessibilityLabel("本周完成进度").accessibilityValue("\(Int(current.fraction * 100))%")
            Text(stateText).font(.system(size: 11)).foregroundStyle(current.exemption == .paused ? Palette.orange : Palette.muted)
            HStack { Label("连续达标 \(HabitMath.weeklyStreak(habit, entries: entries, calendar: cal)) 周", systemImage: "flame.fill").foregroundStyle(Palette.orange); Spacer(); if let fraction = monthRate.fraction { Text("本月 \(Int(fraction * 100))% · \(monthRate.completed)/\(monthRate.total) 周").foregroundStyle(Palette.muted) } else { Text("本月暂无已结算周").foregroundStyle(Palette.muted) } }.font(.system(size: 10))
            if !compact {
                Text("本周 \(settings.calendarText(current.start, format: "M月d日"))–\(settings.calendarText(current.end.addingTimeInterval(-1), format: "M月d日"))，累计记录数量。提醒日不限制记录日；同一天可多次累计。").font(.caption2).foregroundStyle(Palette.muted)
                Text("月完成率只计最后一天落在当月、且已结束的完整周。进行中的本周不预先判失败；首个不完整周与含暂停日的周豁免，记录保留，不打断连续达标。").font(.caption2).foregroundStyle(Palette.muted)
            }
        }
    }
    private var stateText: String {
        switch current.exemption {
        case .paused: return "本周暂停豁免 · 暂停日所在整周不纳入统计"
        case .partialFirstWeek: return "首周体验 · 从下一个完整周纳入完成率与连续记录"
        case .beforeCreation: return "此周早于习惯建立日期"
        case .none: return current.completed ? "本周已达标，继续记录也会保留" : "距离周目标还差 \(max(0, current.target - current.value).formatted()) \(habit.unit)"
        }
    }
}

struct WeeklyHabitHistory: View {
    let habit: Habit
    let entries: [HabitEntry]
    @EnvironmentObject private var settings: AppSettings
    private var weeks: [HabitWeekSummary] { HabitMath.weeklySummaries(habit, weeks: 12, entries: entries, calendar: settings.calendar) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel(title: "最近 12 周", detail: "最长连续达标 \(HabitMath.longestWeeklyStreak(habit, entries: entries, calendar: settings.calendar)) 周")
            ForEach(Array(weeks.reversed())) { week in
                HStack(spacing: 10) {
                    Image(systemName: week.eligible ? (week.completed ? "checkmark.circle.fill" : (week.closed ? "circle" : "clock")) : "minus.circle").foregroundStyle(week.completed ? Color(hex: habit.colorHex) : Palette.muted)
                    Text(settings.calendarText(week.start, format: "M月d日") + "–" + settings.calendarText(week.end.addingTimeInterval(-1), format: "M月d日")).font(.system(size: 11))
                    Spacer()
                    Text("\(week.value.formatted()) / \(habit.weeklyTarget) \(habit.unit)").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    Text(status(week)).font(.system(size: 10)).foregroundStyle(week.completed ? Color(hex: habit.colorHex) : Palette.muted)
                }
            }
        }.appCard()
    }
    private func status(_ week: HabitWeekSummary) -> String {
        switch week.exemption {
        case .beforeCreation: return "未建立"
        case .partialFirstWeek: return "首周豁免"
        case .paused: return "暂停豁免"
        case .none: return week.completed ? "已达标" : (week.closed ? "未达标" : "进行中")
        }
    }
}
