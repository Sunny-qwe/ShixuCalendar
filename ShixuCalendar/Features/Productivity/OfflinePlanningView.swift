import SwiftUI
import SwiftData

struct PlanningSuggestion: Identifiable {
    let task: TodoItem
    let start: Date
    let end: Date
    let afterDeadline: Bool
    var id: UUID { task.id }
}

enum OfflinePlanner {
    /// Busy blocks are merged implicitly by advancing a cursor; every candidate
    /// is bounded by real calendar work periods, including DST and custom days.
    static func freePeriods(from start: Date, days: Int, events: [CalendarEvent], workdays: [Int], workStart: Int, workEnd: Int, calendar: Calendar) -> [DateInterval] {
        guard workStart < workEnd else { return [] }
        let limit = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: start)) ?? start
        let busy = CalendarEngine.occurrences(events: events.filter { $0.availability != "空闲" && $0.status != "cancelled" }, from: start, to: limit, calendar: calendar).sorted { $0.start < $1.start }
        var periods: [DateInterval] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: start)), workdays.contains(calendar.component(.weekday, from: day)), let begin = calendar.date(bySettingHour: workStart, minute: 0, second: 0, of: day), let end = calendar.date(bySettingHour: workEnd, minute: 0, second: 0, of: day), end > start else { continue }
            var cursor = max(start, begin)
            for occurrence in busy where occurrence.start < end && occurrence.end > begin {
                if occurrence.start > cursor { periods.append(DateInterval(start: cursor, end: min(end, occurrence.start))) }
                cursor = max(cursor, occurrence.end)
                if cursor >= end { break }
            }
            if cursor < end { periods.append(DateInterval(start: cursor, end: end)) }
        }
        return periods
    }
    static func suggestions(tasks: [TodoItem], events: [CalendarEvent], from now: Date, days: Int, workdays: [Int], workStart: Int, workEnd: Int, calendar: Calendar) -> [PlanningSuggestion] {
        let alignedStart = Date(timeIntervalSince1970: ceil(now.timeIntervalSince1970 / 300) * 300)
        var slots = freePeriods(from: alignedStart, days: days, events: events, workdays: workdays, workStart: workStart, workEnd: workEnd, calendar: calendar)
        let horizon = calendar.date(byAdding: .day, value: max(1, days), to: now) ?? now.addingTimeInterval(86400)
        let existingIDs = Set(CalendarEngine.occurrences(events: events, from: now, to: horizon, calendar: calendar).compactMap(\.event.linkedTaskID))
        let ranked = tasks.filter { $0.parentID == nil && $0.deletedAt == nil && !$0.isCompleted && $0.status != "cancelled" && !existingIDs.contains($0.id) }.sorted { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            return (lhs.dueAt ?? .distantFuture) < (rhs.dueAt ?? .distantFuture)
        }
        var result: [PlanningSuggestion] = []
        for task in ranked.prefix(30) {
            let duration = Double(max(5, task.estimatedMinutes - task.actualMinutes)) * 60
            let fitting = slots.indices.filter { slots[$0].duration >= duration }
            let onTime = fitting.first { slots[$0].start.addingTimeInterval(duration) <= (task.dueAt ?? .distantFuture) }
            guard let index = onTime ?? fitting.first else { continue }
            let start = slots[index].start, end = start.addingTimeInterval(duration)
            result.append(PlanningSuggestion(task: task, start: start, end: end, afterDeadline: task.dueAt.map { end > $0 } ?? false))
            if end < slots[index].end { slots[index] = DateInterval(start: end, end: slots[index].end) } else { slots.remove(at: index) }
        }
        return result
    }
}

struct OfflinePlanningView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query private var tasks: [TodoItem]
    @Query private var events: [CalendarEvent]
    @Query private var sessions: [FocusSession]
    @Query private var folders: [CalendarFolder]
    @State private var days = 7
    @State private var proposals: [PlanningSuggestion] = []
    @State private var selected: Set<UUID> = []
    @State private var generated = false
    @State private var result: String?
    @State private var error: String?
    @State private var breakdownTask: TodoItem?
    @State private var checklistEvent: CalendarEvent?
    @State private var showTaskBreakdown = false
    @State private var showChecklist = false
    @State private var reportDays = 1
    @State private var now = Date()
    private var cal: Calendar { settings.calendar }
    private var freeToday: Double { OfflinePlanner.freePeriods(from: now, days: 1, events: events, workdays: settings.workdays, workStart: settings.workStart, workEnd: settings.workEnd, calendar: cal).reduce(0) { $0 + $1.duration / 60 } }
    private var eligibleTasks: [TodoItem] { tasks.filter { $0.parentID == nil && $0.deletedAt == nil && !$0.isCompleted && $0.status != "cancelled" } }
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                introduction
                summaryCard
                VStack(alignment: .leading, spacing: 15) {
                    SectionLabel(title: "给待办安排一点时间")
                    Picker("规划范围", selection: $days) { Text("今天").tag(1); Text("未来 3 天").tag(3); Text("未来 7 天").tag(7) }.pickerStyle(.segmented)
                    Text("按优先级、截止时间和预计耗时安排，在工作日 \(String(format: "%02d:00–%02d:00", settings.workStart, settings.workEnd)) 中避开忙碌日程。").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    PrimaryButton(title: generated ? "重新生成建议" : "查看可用时间与安排建议", action: generate)
                }.appCard()
                if generated { proposalCard }
                if let result { Label(result, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(Palette.green).frame(maxWidth: .infinity, alignment: .leading).appCard() }
                if let error { ErrorBanner(message: error) }
                breakdownCard
                checklistCard
            }.padding(20)
        }.pageBackground().navigationTitle("智能规划").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showTaskBreakdown) { if let breakdownTask { TaskBreakdownView(task: breakdownTask) } }
            .sheet(isPresented: $showChecklist) { if let checklistEvent { MeetingChecklistView(event: checklistEvent) } }
    }
    private var introduction: some View {
        VStack(alignment: .leading, spacing: 12) { HStack { Image(systemName: "sparkles").font(.system(size: 27)).foregroundStyle(Palette.purple.gradient); Text("把时间安排得刚刚好").font(.system(size: 22, weight: .bold)) }; Text("本机规则规划 · 不联网").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.purple).padding(.horizontal, 10).padding(.vertical, 5).background(Palette.purple.opacity(0.1), in: Capsule()); Text("根据你保存的日程与待办计算建议。所有安排、拆解和清单都先展示预览，由你确认保存。").font(.system(size: 12)).foregroundStyle(Palette.muted) }.padding(.vertical, 10)
    }
    private var summaryCard: some View {
        let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        let start = cal.date(byAdding: .day, value: -reportDays, to: end)!
        let scheduled = CalendarEngine.occurrences(events: events, from: start, to: end, calendar: cal)
        let completed = tasks.filter { $0.parentID == nil && $0.deletedAt == nil && $0.completedAt.map { $0 >= start && $0 < end } == true }.count
        let focus = sessions.reduce(0) { $0 + StatisticsMath.focusMinutes($1, from: start, to: min(now, end)) }
        return VStack(alignment: .leading, spacing: 15) {
            HStack { SectionLabel(title: reportDays == 1 ? "今日回顾" : "最近 7 天回顾"); Picker("摘要范围", selection: $reportDays) { Text("日").tag(1); Text("周").tag(7) }.pickerStyle(.segmented).frame(width: 100) }
            HStack { summaryValue("日程安排", value: "\(scheduled.count) 项", color: Palette.blue); Spacer(); summaryValue("完成待办", value: "\(completed) 项", color: Palette.green); Spacer(); summaryValue("有效专注", value: "\(Int(focus)) 分钟", color: Palette.purple) }
            Divider()
            Text("今天的工作时间还剩 \(Int(freeToday)) 分钟空闲。\(eligibleTasks.isEmpty ? "清单已经清空，给自己一点放松时间。" : "有 \(eligibleTasks.count) 个待办可以继续推进。")").font(.system(size: 12)).foregroundStyle(Palette.muted)
            ShareLink(item: "时序 Calendar · \(reportDays == 1 ? "今日" : "本周")回顾\n日程 \(scheduled.count) 项，完成待办 \(completed) 项，有效专注 \(Int(focus)) 分钟。") { Label("分享这份小结", systemImage: "square.and.arrow.up").font(.system(size: 12)) }
        }.appCard()
    }
    private func summaryValue(_ label: String, value: String, color: Color) -> some View { VStack(alignment: .leading, spacing: 7) { Text(value).font(.system(size: 21, weight: .semibold, design: .rounded)).foregroundStyle(color); Text(label).font(.system(size: 10)).foregroundStyle(Palette.muted) } }
    private var proposalCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionLabel(title: "安排预览", detail: "\(proposals.count) 项建议")
            if proposals.isEmpty { EmptyState(symbol: "calendar.badge.exclamationmark", title: "当前没有可安排的待办", message: "工作时间可能已排满，或待办已有日程。较长任务可先拆解，再调整预计耗时。") }
            ForEach(proposals) { proposal in HStack(alignment: .top, spacing: 11) { Button { if selected.contains(proposal.id) { selected.remove(proposal.id) } else { selected.insert(proposal.id) } } label: { Image(systemName: selected.contains(proposal.id) ? "checkmark.circle.fill" : "circle").font(.system(size: 23)).foregroundStyle(selected.contains(proposal.id) ? settings.accent : Palette.muted) }; VStack(alignment: .leading, spacing: 6) { Text(proposal.task.title).font(.system(size: 15, weight: .medium)); Text("\(settings.calendarText(proposal.start, format: "M月d日 EEE")) \(settings.timeText(proposal.start))–\(settings.timeText(proposal.end))").font(.system(size: 11)).foregroundStyle(Palette.muted); if proposal.afterDeadline { Label("空闲时段晚于截止时间，请确认是否调整任务计划", systemImage: "exclamationmark.circle").font(.system(size: 10)).foregroundStyle(Palette.danger) } }; Spacer() } }
            if !proposals.isEmpty { PrimaryButton(title: "确认安排 \(selected.count) 项", action: confirm).disabled(selected.isEmpty); Text("保存为关联待办的日程，已有日程不会被覆盖。任务截止日期保持不变。").font(.system(size: 10)).foregroundStyle(Palette.muted) }
        }.appCard()
    }
    private var breakdownCard: some View {
        VStack(alignment: .leading, spacing: 14) { SectionLabel(title: "把大任务拆成小步骤"); if eligibleTasks.isEmpty { Text("先创建一个待办，再把它拆成可执行的小步骤。").font(.subheadline).foregroundStyle(Palette.muted) }; ForEach(Array(eligibleTasks.sorted { $0.estimatedMinutes > $1.estimatedMinutes }.prefix(5))) { task in Button { breakdownTask = task; showTaskBreakdown = true } label: { HStack { Label(task.title, systemImage: "list.bullet.indent").font(.system(size: 13)).foregroundStyle(.primary); Spacer(); Text("拆解").font(.system(size: 11)).foregroundStyle(settings.accent) } } } }.appCard()
    }
    private var checklistCard: some View {
        let meetings = events.filter { $0.deletedAt == nil && $0.status != "cancelled" && ($0.category == "会议" || $0.symbol == "video") && $0.endAt > now }.sorted { $0.startAt < $1.startAt }
        return VStack(alignment: .leading, spacing: 14) { SectionLabel(title: "为会议提前准备"); if meetings.isEmpty { Text("接下来的会议会显示在这里，可一键预览准备清单。").font(.subheadline).foregroundStyle(Palette.muted) }; ForEach(Array(meetings.prefix(3))) { event in Button { checklistEvent = event; showChecklist = true } label: { HStack { Image(systemName: "video").foregroundStyle(settings.accent); Text(event.title).font(.system(size: 13)).foregroundStyle(.primary); Spacer(); Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(Palette.muted) } } } }.appCard()
    }
    private func generate() { now = Date(); proposals = OfflinePlanner.suggestions(tasks: tasks, events: events, from: now, days: days, workdays: settings.workdays, workStart: settings.workStart, workEnd: settings.workEnd, calendar: cal); selected = Set(proposals.filter { !$0.afterDeadline }.map(\.id)); generated = true; result = nil; error = nil }
    private func confirm() {
        guard !selected.isEmpty else { return }
        var added: [CalendarEvent] = []
        let folder = folders.first(where: \.isDefault)
        do {
            for proposal in proposals where selected.contains(proposal.id) {
                guard !proposal.task.isCompleted && proposal.task.deletedAt == nil else { throw PlanningError.changed }
                guard proposal.start >= Date() else { throw PlanningError.changed }
                guard !events.contains(where: { $0.linkedTaskID == proposal.id && $0.deletedAt == nil && $0.status != "cancelled" && $0.endAt > Date() }) else { throw PlanningError.changed }
                let candidate = CalendarEvent(title: proposal.task.title, startAt: proposal.start, endAt: proposal.end, colorHex: folder?.colorHex ?? settings.accentHex, calendarID: folder?.id); candidate.linkedTaskID = proposal.task.id; candidate.notes = proposal.task.notes; candidate.category = "工作"; candidate.timeZoneID = settings.timeZoneID; candidate.reminderMinutes = proposal.task.reminderMinutes < 0 ? [] : [proposal.task.reminderMinutes]
                guard CalendarEngine.conflicts(for: candidate, events: events + added, calendar: cal).isEmpty else { throw PlanningError.changed }; context.insert(candidate); added.append(candidate)
            }
            try context.save(); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) }; result = "已将 \(added.count) 个待办安排到日历。"; proposals = []; selected = []; generated = false; error = nil
        } catch { for event in added { context.delete(event) }; self.error = error.localizedDescription }
    }
    private enum PlanningError: LocalizedError { case changed; var errorDescription: String? { "数据已变化，或建议时段出现冲突，请重新生成安排。" } }
}

private struct BreakdownStep: Identifiable { var id = UUID(); var title: String; var minutes: Int }
private struct TaskBreakdownView: View {
    let task: TodoItem
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var tasks: [TodoItem]
    @State private var steps: [BreakdownStep] = []
    @State private var error: String?
    private var existing: Bool { tasks.contains { $0.parentID == task.id && $0.deletedAt == nil } }
    var body: some View {
        NavigationStack { Form { Section { Text(task.title).font(.headline); Text("本机按预计耗时拆成短步骤，你可以修改每个步骤的名称和时长。").font(.caption).foregroundStyle(.secondary) }; if existing { Section { ErrorBanner(message: "此待办已有子任务，请在待办详情中管理，避免重复创建。") } } else { Section("步骤预览") { ForEach($steps) { $step in VStack(alignment: .leading, spacing: 8) { TextField("步骤名称", text: $step.title); Stepper("预计 \(step.minutes) 分钟", value: $step.minutes, in: 5...480, step: 5) } }; Button("再加一步", systemImage: "plus") { steps.append(BreakdownStep(title: "", minutes: 25)) } }; Section { Button("确认创建 \(steps.count) 个子任务", action: save).disabled(steps.isEmpty) } }; if let error { ErrorBanner(message: error) } }.navigationTitle("拆解待办").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } } }.onAppear { guard steps.isEmpty else { return }; let total = max(15, task.estimatedMinutes), count = min(12, max(3, Int(ceil(Double(total) / 25)))); steps = (0..<count).map { index in let title = index == 0 ? "准备：\(task.title)" : (index == count - 1 ? "检查并完成：\(task.title)" : "执行第 \(index) 步：\(task.title)"); return BreakdownStep(title: title, minutes: max(5, Int(ceil(Double(total) / Double(count) / 5)) * 5)) } }
    }
    private func save() { guard !existing else { return }; guard steps.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { error = "请填写每个步骤的名称"; return }; var inserted: [TodoItem] = []; for (index, step) in steps.enumerated() { let child = TodoItem(title: step.title, dueAt: task.dueAt, priority: task.priority, listID: task.listID); child.parentID = task.id; child.goalID = task.goalID; child.estimatedMinutes = step.minutes; child.sortOrder = index; child.reminderMinutes = -1; context.insert(child); inserted.append(child) }; do { try context.save(); dismiss() } catch { for child in inserted { context.delete(child) }; self.error = error.localizedDescription } }
}

private struct MeetingChecklistView: View {
    let event: CalendarEvent
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query private var tasks: [TodoItem]
    @State private var titles: [String] = []
    @State private var error: String?
    var body: some View {
        NavigationStack { Form { Section { Text(event.title).font(.headline); Text("检查准备清单，确认后保存为会议前的待办。").font(.caption).foregroundStyle(.secondary) }; Section("可编辑的清单") { ForEach(titles.indices, id: \.self) { index in TextField("准备事项", text: $titles[index]) } }; Section { Button("确认创建准备清单", action: save) }; if let error { ErrorBanner(message: error) } }.navigationTitle("会议准备").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } } }.onAppear { if titles.isEmpty { titles = ["确认「\(event.title)」的议题与目标", "准备会议资料与待讨论的问题", event.location.isEmpty ? "确认参会人和会议地点 / 链接" : "检查会议地点与设备：\(event.location)"] } }
    }
    private func save() {
        let marker = "meeting-prep:" + event.id.uuidString
        guard !tasks.contains(where: { $0.deletedAt == nil && $0.tags.split(separator: ",").contains(Substring(marker)) }) else { error = "这场会议已有准备清单，请到待办中查看。"; return }
        guard titles.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { error = "请填写每个准备事项"; return }
        let due = max(Date(), event.startAt.addingTimeInterval(-3600)), parent = TodoItem(title: "会议准备：\(event.title)", priority: 2); parent.dueAt = due; parent.tags = marker; parent.notes = "相关会议：\(event.title)\n\(settings.calendarText(event.startAt, format: "yyyy-MM-dd HH:mm"))"; context.insert(parent)
        var children: [TodoItem] = []
        for (index, title) in titles.enumerated() { let child = TodoItem(title: title, dueAt: due); child.parentID = parent.id; child.sortOrder = index; child.reminderMinutes = -1; context.insert(child); children.append(child) }
        do { try context.save(); Task { await NotificationService.shared.reschedule(context: context) }; dismiss() } catch { for child in children { context.delete(child) }; context.delete(parent); self.error = error.localizedDescription }
    }
}
