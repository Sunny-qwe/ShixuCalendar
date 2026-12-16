import SwiftUI
import SwiftData
import Charts

private struct DailyTimePoint: Identifiable { let date: Date; let planned: Double; let actual: Double; var id: Date { date } }
private struct CategoryTimePoint: Identifiable { let category: String; let minutes: Double; let color: String; var id: String { category } }

enum StatisticsMath {
    static func completedRate(tasks: [TodoItem]) -> Double { let active = tasks.filter { $0.deletedAt == nil && $0.parentID == nil && $0.status != "cancelled" }; return active.isEmpty ? 0 : Double(active.filter(\.isCompleted).count) / Double(active.count) }
    static func overlapMinutes(start: Date, end: Date, from: Date, to: Date) -> Double { max(0, min(end, to).timeIntervalSince(max(start, from)) / 60) }
    static func focusMinutes(_ session: FocusSession, from: Date, to: Date) -> Double { guard session.kind != "break", session.startAt < to, session.endAt > from else { return 0 }; let span = session.endAt.timeIntervalSince(session.startAt); guard span > 0 else { return 0 }; return min(max(0, session.durationMinutes), overlapMinutes(start: session.startAt, end: session.endAt, from: from, to: to) * max(0, session.durationMinutes) * 60 / span) }
}

struct StatisticsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Query private var tasks: [TodoItem]
    @Query private var events: [CalendarEvent]
    @Query private var sessions: [FocusSession]
    @Query private var habits: [Habit]
    @Query private var entries: [HabitEntry]
    @State private var range = 7
    @State private var offset = 0
    private var cal: Calendar { settings.calendar }
    private var end: Date { let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))!; return cal.date(byAdding: .day, value: offset * range, to: tomorrow)! }
    private var start: Date { cal.date(byAdding: .day, value: -range, to: end)! }
    private var occurrences: [EventOccurrence] { CalendarEngine.occurrences(events: events.filter { $0.status != "cancelled" }, from: start, to: end, calendar: cal) }
    private var actualMinutes: Double { sessions.reduce(0) { $0 + StatisticsMath.focusMinutes($1, from: start, to: end) } }
    private var rangeTasks: [TodoItem] { tasks.filter { $0.deletedAt == nil && $0.parentID == nil && $0.status != "cancelled" && (($0.dueAt.map { $0 >= start && $0 < end } == true) || ($0.completedAt.map { $0 >= start && $0 < end } == true)) } }
    private var daily: [DailyTimePoint] {
        (0..<range).compactMap { index in
            guard let day = cal.date(byAdding: .day, value: index, to: start), let next = cal.date(byAdding: .day, value: 1, to: day) else { return nil }
            let planned = occurrences.filter { !$0.event.isAllDay }.reduce(0) { $0 + StatisticsMath.overlapMinutes(start: $1.start, end: $1.end, from: day, to: next) }
            let actual = sessions.reduce(0) { $0 + StatisticsMath.focusMinutes($1, from: day, to: next) }
            return DailyTimePoint(date: day, planned: planned, actual: actual)
        }
    }
    private var categories: [CategoryTimePoint] {
        let groups = Dictionary(grouping: occurrences.filter { !$0.event.isAllDay }, by: { $0.event.category })
        return groups.map { key, values in CategoryTimePoint(category: key, minutes: values.reduce(0) { $0 + StatisticsMath.overlapMinutes(start: $1.start, end: $1.end, from: start, to: end) }, color: values.first?.event.colorHex ?? "3978FF") }.sorted { $0.minutes > $1.minutes }
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Picker("统计周期", selection: $range) { Text("日").tag(1); Text("周").tag(7); Text("月").tag(30) }.pickerStyle(.segmented).onChange(of: range) { _, _ in offset = 0 }
                HStack { Button { offset -= 1 } label: { Image(systemName: "chevron.left") }; Spacer(); Text("\(start.formatted(.dateTime.month().day())) — \(end.addingTimeInterval(-1).formatted(.dateTime.month().day()))").font(.system(size: 14, weight: .medium)); Spacer(); Button { offset += 1 } label: { Image(systemName: "chevron.right") }.disabled(offset >= 0) }.padding(.horizontal, 4)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) { metric("专注时长", value: duration(actualMinutes), symbol: "timer", color: Palette.blue); metric("已完成待办", value: "\(rangeTasks.filter(\.isCompleted).count) 项", symbol: "checkmark.circle", color: Palette.green); metric("计划时间", value: duration(daily.reduce(0) { $0 + $1.planned }), symbol: "calendar", color: Palette.purple); metric("待办完成率", value: "\(Int(StatisticsMath.completedRate(tasks: rangeTasks) * 100))%", symbol: "chart.pie", color: Palette.orange) }
                VStack(alignment: .leading, spacing: 16) {
                    SectionLabel(title: "时间投入", detail: "分钟")
                    if daily.allSatisfy({ $0.actual == 0 && $0.planned == 0 }) { EmptyState(symbol: "chart.bar", title: "让时间的轨迹，慢慢清晰", message: "创建日程或完成一次专注后，即可查看趋势") } else {
                        Chart(daily) { point in BarMark(x: .value("日期", point.date, unit: .day), y: .value("分钟", point.planned)).foregroundStyle(by: .value("类型", "计划")).position(by: .value("类型", "计划")); BarMark(x: .value("日期", point.date, unit: .day), y: .value("分钟", point.actual)).foregroundStyle(by: .value("类型", "实际专注")).position(by: .value("类型", "实际专注")) }.chartForegroundStyleScale(["计划": Palette.purple.opacity(0.6), "实际专注": Palette.blue]).chartXAxis { AxisMarks(values: .stride(by: .day, count: range == 30 ? 5 : 1)) { _ in AxisValueLabel(format: .dateTime.day()) } }.chartLegend(position: .bottom, alignment: .leading).frame(height: 205)
                    }
                    Text("计划时间按日程与所选日期的重叠时间计算，不包含全天事项；重叠日程会分别计入。实际专注来自计时和手动记录，暂停时间不计入。").font(.system(size: 10)).foregroundStyle(Palette.muted)
                }.appCard()
                categoryCard
                habitsCard
                VStack(alignment: .leading, spacing: 14) { SectionLabel(title: "计划与实际"); let linked = tasks.filter { $0.deletedAt == nil && $0.parentID == nil && ($0.dueAt.map { $0 >= start && $0 < end } == true || $0.completedAt.map { $0 >= start && $0 < end } == true) }; if linked.isEmpty { Text("所选日期没有任务时间记录").font(.subheadline).foregroundStyle(Palette.muted) }; ForEach(Array(linked.prefix(15))) { task in HStack { Text(task.title).font(.system(size: 13)).lineLimit(1); Spacer(); Text("\(task.estimatedMinutes) / \(task.actualMinutes) 分").font(.system(size: 11)).foregroundStyle(Palette.muted) } }; if !linked.isEmpty { Text("预计 / 实际耗时；实际耗时包括计时记录和任务内手动填写的耗时。").font(.system(size: 10)).foregroundStyle(Palette.muted) } }.appCard()
            }.padding(20)
        }.pageBackground().navigationTitle("时间统计").navigationBarTitleDisplayMode(.inline)
    }
    private var categoryCard: some View {
        VStack(alignment: .leading, spacing: 16) { SectionLabel(title: "日程分类分布"); if categories.isEmpty { EmptyState(symbol: "chart.pie", title: "还没有分类数据", message: "日程的分类和时长会在这里汇总") } else { HStack(spacing: 24) { Chart(categories) { category in SectorMark(angle: .value("分钟", category.minutes), innerRadius: .ratio(0.68), angularInset: 2).foregroundStyle(Color(hex: category.color)).cornerRadius(4) }.frame(width: 125, height: 125).accessibilityLabel("日程分类环形图"); VStack(alignment: .leading, spacing: 12) { ForEach(categories) { category in HStack(spacing: 7) { Circle().fill(Color(hex: category.color)).frame(width: 7, height: 7); Text(category.category).font(.system(size: 12)); Spacer(); Text(duration(category.minutes)).font(.system(size: 11)).foregroundStyle(Palette.muted) } } } } } }.appCard()
    }
    private var habitsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel(title: "习惯的力量")
            let visible = habits.filter { !$0.isArchived }
            if visible.isEmpty { Text("添加一个习惯，记录日积月累的改变").font(.subheadline).foregroundStyle(Palette.muted) }
            ForEach(visible) { habit in
                if habit.frequency == "weekly" {
                    let result = HabitMath.weeklyRate(habit, from: start, to: end, entries: entries, calendar: cal)
                    HStack(spacing: 10) { Image(systemName: habit.symbol).foregroundStyle(Color(hex: habit.colorHex)).frame(width: 22); VStack(alignment: .leading, spacing: 4) { Text(habit.title).font(.system(size: 13)); Text("每周累计 \(habit.weeklyTarget) \(habit.unit)").font(.system(size: 9)).foregroundStyle(Palette.muted) }; Spacer(); if let fraction = result.fraction { ProgressView(value: fraction).tint(Color(hex: habit.colorHex)).frame(width: 60); Text("\(result.completed)/\(result.total) 周").font(.system(size: 11)).foregroundStyle(Palette.muted) } else { Text("暂无已结算周").font(.system(size: 10)).foregroundStyle(Palette.muted) } }
                } else {
                    let dueDays = (0..<range).compactMap { cal.date(byAdding: .day, value: $0, to: start) }.filter { HabitMath.isDue(habit, on: $0, calendar: cal) && $0 <= Date() }
                    let completed = dueDays.filter { HabitMath.value(for: habit.id, on: $0, entries: entries, calendar: cal) >= habit.targetValue }.count
                    HStack(spacing: 10) { Image(systemName: habit.symbol).foregroundStyle(Color(hex: habit.colorHex)).frame(width: 22); Text(habit.title).font(.system(size: 13)); Spacer(); ProgressView(value: dueDays.isEmpty ? 0 : Double(completed) / Double(dueDays.count)).tint(Color(hex: habit.colorHex)).frame(width: 75); Text("\(completed)/\(dueDays.count) 天").font(.system(size: 11)).foregroundStyle(Palette.muted) }
                }
            }
            Text("每日习惯只计建立后的坚持日，暂停日不计入完成率。每周习惯按周末日期落入所选区间的已结束完整周结算；首周不足一周、暂停覆盖的整周豁免，进行中的周不预先判失败。").font(.system(size: 10)).foregroundStyle(Palette.muted)
        }.appCard()
    }
    private func metric(_ title: String, value: String, symbol: String, color: Color) -> some View { VStack(alignment: .leading, spacing: 12) { Label(title, systemImage: symbol).font(.system(size: 12)).foregroundStyle(Palette.muted); Text(value).font(.system(size: 23, weight: .semibold, design: .rounded)).foregroundStyle(color) }.frame(maxWidth: .infinity, alignment: .leading).appCard() }
    private func duration(_ minutes: Double) -> String { let total = Int(minutes.rounded()); return total >= 60 ? "\(total / 60) 时 \(total % 60) 分" : "\(total) 分钟" }
}
