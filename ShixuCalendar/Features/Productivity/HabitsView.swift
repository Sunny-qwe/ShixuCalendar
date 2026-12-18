import SwiftUI
import SwiftData

enum HabitMath {
    static func value(for habitID: UUID, on day: Date, entries: [HabitEntry], calendar: Calendar) -> Double { entries.filter { $0.habitID == habitID && calendar.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.value } }
    static func isDue(_ habit: Habit, on day: Date, calendar: Calendar) -> Bool {
        guard habit.frequency != "weekly" else { return false }
        let start = calendar.startOfDay(for: day)
        guard start >= calendar.startOfDay(for: habit.createdAt), habit.weekdays.contains(calendar.component(.weekday, from: day)) else { return false }
        if habit.isPaused, let pausedAt = habit.pausedAt, start >= calendar.startOfDay(for: pausedAt) { return false }
        for index in stride(from: 0, to: habit.pausedIntervals.count - habit.pausedIntervals.count % 2, by: 2) {
            if start >= calendar.startOfDay(for: habit.pausedIntervals[index]) && start < calendar.startOfDay(for: habit.pausedIntervals[index + 1]) { return false }
        }
        return true
    }
    static func togglePause(_ habit: Habit, now: Date = Date()) {
        if habit.isPaused { if let start = habit.pausedAt { habit.pausedIntervals.append(contentsOf: [start, now]) }; habit.pausedAt = nil; habit.isPaused = false }
        else { habit.pausedAt = now; habit.isPaused = true }
    }
    static func streak(_ habit: Habit, entries: [HabitEntry], now: Date = Date(), calendar: Calendar) -> Int {
        var day = calendar.startOfDay(for: now), streak = 0
        for index in 0..<36_600 {
            if day < calendar.startOfDay(for: habit.createdAt) { break }
            if isDue(habit, on: day, calendar: calendar) {
                let completed = value(for: habit.id, on: day, entries: entries, calendar: calendar) >= habit.targetValue
                if completed { streak += 1 } else if index != 0 { break }
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }; day = previous
        }
        return streak
    }
    static func longestStreak(_ habit: Habit, entries: [HabitEntry], now: Date = Date(), calendar: Calendar) -> Int {
        var day = calendar.startOfDay(for: habit.createdAt), current = 0, longest = 0
        for _ in 0..<36_600 {
            guard day <= now else { break }
            if isDue(habit, on: day, calendar: calendar) {
                if value(for: habit.id, on: day, entries: entries, calendar: calendar) >= habit.targetValue { current += 1; longest = max(longest, current) } else { current = 0 }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }; day = next
        }
        return longest
    }
    static func rate(_ habit: Habit, entries: [HabitEntry], days: Int, now: Date = Date(), calendar: Calendar) -> Double {
        var due = 0, complete = 0
        for offset in 0..<max(0, days) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: now)), isDue(habit, on: day, calendar: calendar) else { continue }
            due += 1; if value(for: habit.id, on: day, entries: entries, calendar: calendar) >= habit.targetValue { complete += 1 }
        }
        return due == 0 ? 0 : Double(complete) / Double(due)
    }
}

struct HabitsView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \Habit.createdAt) private var habits: [Habit]
    @Query private var entries: [HabitEntry]
    @State private var editor = false
    @State private var editing: Habit?
    @State private var showArchived = false
    @State private var error: String?
    private var visible: [Habit] { habits.filter { $0.isArchived == showArchived } }
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack { VStack(alignment: .leading, spacing: 6) { Text("让好习惯，慢慢发生").font(.system(size: 23, weight: .bold)); Text("无需完美，坚持就有意义").font(.system(size: 13)).foregroundStyle(Palette.muted) }; Spacer(); Image(systemName: "leaf.fill").font(.system(size: 36)).foregroundStyle(Palette.green.gradient) }.padding(.vertical, 12)
                HStack { Text(Date().formatted(.dateTime.month().day().weekday().locale(Locale(identifier: "zh_CN")))).font(.subheadline); Spacer(); Button(showArchived ? "查看当前" : "已归档") { showArchived.toggle() }.font(.caption) }
                if let error { ErrorBanner(message: error) }
                if visible.isEmpty { EmptyState(symbol: "leaf", title: showArchived ? "还没有归档习惯" : "种下一个小小的习惯", message: "阅读、喝水、运动，选择一件开始吧").appCard() }
                ForEach(visible) { habit in if habit.frequency == "weekly" { weeklyHabitCard(habit) } else { habitCard(habit) } }
            }.padding(20)
        }.pageBackground().navigationTitle("习惯打卡").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { AddButton { editing = nil; editor = true } } }
            .sheet(isPresented: $editor) { HabitEditorView(habit: editing) }
    }
    private func habitCard(_ habit: Habit) -> some View {
        let amount = HabitMath.value(for: habit.id, on: Date(), entries: entries, calendar: settings.calendar)
        let complete = amount >= habit.targetValue
        let due = HabitMath.isDue(habit, on: Date(), calendar: settings.calendar)
        return VStack(spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: habit.symbol).font(.system(size: 23)).foregroundStyle(Color(hex: habit.colorHex)).frame(width: 45, height: 45).background(Color(hex: habit.colorHex).opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                NavigationLink { HabitDetailView(habit: habit) } label: { VStack(alignment: .leading, spacing: 5) { Text(habit.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary); Text(habit.isPaused ? "暂停中，好好休息一下" : (due ? "今天 \(amount.formatted()) / \(habit.targetValue.formatted()) \(habit.unit)" : "今天休息")).font(.system(size: 12)).foregroundStyle(Palette.muted) }.frame(maxWidth: .infinity, alignment: .leading) }
                if !habit.isPaused && !habit.isArchived && due {
                    Button { quickCheck(habit, current: amount, complete: complete) } label: { Image(systemName: complete ? "checkmark.circle.fill" : "plus.circle").font(.system(size: 30, weight: .light)).foregroundStyle(complete ? Color(hex: habit.colorHex) : Palette.muted) }.accessibilityLabel(complete ? "撤销今天打卡" : "增加一次记录")
                }
            }
            HStack { Label("连续 \(HabitMath.streak(habit, entries: entries, calendar: settings.calendar)) 天", systemImage: "flame.fill").foregroundStyle(Palette.orange); Spacer(); Text("本周 \(Int(HabitMath.rate(habit, entries: entries, days: 7, calendar: settings.calendar) * 100))%").foregroundStyle(Palette.muted) }.font(.system(size: 11))
            HStack(spacing: 7) {
                ForEach(0..<7, id: \.self) { offset in
                    let day = settings.calendar.date(byAdding: .day, value: offset - 6, to: Date())!
                    let done = HabitMath.value(for: habit.id, on: day, entries: entries, calendar: settings.calendar) >= habit.targetValue
                    VStack(spacing: 5) { Text(day.formatted(.dateTime.weekday(.narrow).locale(Locale(identifier: "zh_CN")))).font(.system(size: 10)).foregroundStyle(Palette.muted); Image(systemName: done ? "checkmark" : "minus").font(.system(size: 10, weight: .semibold)).foregroundStyle(done ? .white : Palette.muted.opacity(0.55)).frame(maxWidth: .infinity).frame(height: 28).background(done ? Color(hex: habit.colorHex) : Color(hex: habit.colorHex).opacity(0.07), in: RoundedRectangle(cornerRadius: 8)) }
                }
            }
        }.appCard().contextMenu { Button("编辑", systemImage: "pencil") { editing = habit; editor = true }; Button(habit.isPaused ? "恢复习惯" : "暂停习惯", systemImage: habit.isPaused ? "play" : "pause") { HabitMath.togglePause(habit); save() }; Button(habit.isArchived ? "恢复归档" : "归档", systemImage: "archivebox") { habit.isArchived.toggle(); save() } }
    }
    private func quickCheck(_ habit: Habit, current: Double, complete: Bool) {
        let today = entries.filter { $0.habitID == habit.id && settings.calendar.isDateInToday($0.date) }
        if complete { for entry in today { context.delete(entry) } }
        else { context.insert(HabitEntry(habitID: habit.id, value: min(habit.targetValue - current, habit.targetValue == 1 ? 1 : max(1, habit.targetValue / 8)))) }
        save()
    }
    private func weeklyHabitCard(_ habit: Habit) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: habit.symbol).font(.system(size: 23)).foregroundStyle(Color(hex: habit.colorHex)).frame(width: 45, height: 45).background(Color(hex: habit.colorHex).opacity(0.12), in: RoundedRectangle(cornerRadius: 15))
                NavigationLink { HabitDetailView(habit: habit) } label: { VStack(alignment: .leading, spacing: 5) { Text(habit.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.primary); Text(habit.isPaused ? "暂停中，好好休息一下" : "每周累计 \(habit.weeklyTarget) \(habit.unit)").font(.system(size: 12)).foregroundStyle(Palette.muted) }.frame(maxWidth: .infinity, alignment: .leading) }
                if !habit.isPaused && !habit.isArchived {
                    if habit.unit == "次" { Button { context.insert(HabitEntry(habitID: habit.id, value: 1)); save() } label: { Image(systemName: "plus.circle").font(.system(size: 30, weight: .light)).foregroundStyle(Color(hex: habit.colorHex)) }.accessibilityLabel("增加一次记录") }
                    else { NavigationLink { HabitDetailView(habit: habit) } label: { Image(systemName: "plus.circle").font(.system(size: 30, weight: .light)).foregroundStyle(Color(hex: habit.colorHex)) }.accessibilityLabel("填写实际完成数量") }
                }
            }
            WeeklyHabitProgress(habit: habit, entries: entries, compact: true)
        }.appCard().contextMenu { Button("编辑", systemImage: "pencil") { editing = habit; editor = true }; Button(habit.isPaused ? "恢复习惯" : "暂停习惯", systemImage: habit.isPaused ? "play" : "pause") { HabitMath.togglePause(habit); save() }; Button(habit.isArchived ? "恢复归档" : "归档", systemImage: "archivebox") { habit.isArchived.toggle(); save() } }
    }
    private func save() { do { try DataStore.save(context: context); Task { await NotificationService.shared.reschedule(context: context) } } catch { self.error = error.localizedDescription } }
}

struct HabitDetailView: View {
    let habit: Habit
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @Query private var entries: [HabitEntry]
    @Query private var events: [CalendarEvent]
    @State private var date = Date()
    @State private var value = 1.0
    @State private var note = ""
    @State private var editing = false
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var showLinkedComposer = false
    @State private var selectedLinkedEvent: CalendarEvent?
    private var linkedEvents: [CalendarEvent] { events.filter { $0.linkedHabitID == habit.id && $0.deletedAt == nil && $0.status != "cancelled" }.sorted { $0.startAt < $1.startAt } }
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 10) { Image(systemName: habit.symbol).font(.system(size: 48)).foregroundStyle(Color(hex: habit.colorHex).gradient); Text(habit.title).font(.title2.bold()); Text("\(habit.frequency == "weekly" ? "每周累计 \(habit.weeklyTarget)" : "每天 \(habit.targetValue.formatted())") \(habit.unit) · \(habit.isPaused ? "暂停中" : "正在坚持")").font(.subheadline).foregroundStyle(Palette.muted) }.frame(maxWidth: .infinity).padding(.vertical, 20)
                if habit.frequency == "weekly" { WeeklyHabitProgress(habit: habit, entries: entries).appCard(); WeeklyHabitHistory(habit: habit, entries: entries) }
                else {
                    HStack { statistic("当前连续", value: "\(HabitMath.streak(habit, entries: entries, calendar: settings.calendar)) 天"); Spacer(); statistic("最长连续", value: "\(HabitMath.longestStreak(habit, entries: entries, calendar: settings.calendar)) 天"); Spacer(); statistic("30 天完成", value: "\(Int(HabitMath.rate(habit, entries: entries, days: 30, calendar: settings.calendar) * 100))%") }.appCard()
                    VStack(alignment: .leading, spacing: 12) { SectionLabel(title: "最近 12 周", detail: "颜色越深，完成越多"); LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 12), spacing: 5) { ForEach(0..<84, id: \.self) { index in let day = settings.calendar.date(byAdding: .day, value: index - 83, to: Date())!; let fraction = min(1, HabitMath.value(for: habit.id, on: day, entries: entries, calendar: settings.calendar) / max(0.0001, habit.targetValue)); RoundedRectangle(cornerRadius: 4).fill(Color(hex: habit.colorHex).opacity(fraction > 0 ? 0.2 + fraction * 0.8 : 0.07)).frame(height: 18).accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted))，完成 \(Int(fraction * 100))%") } } }.appCard()
                }
                linkedEventCard
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "记录与补卡")
                    DatePicker("日期", selection: $date, in: min(habit.createdAt, Date())...Date(), displayedComponents: .date).environment(\.timeZone, settings.calendar.timeZone)
                    HStack { Text("完成数量（\(habit.unit)）"); Spacer(); TextField("数值", value: $value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90) }
                    TextField("写下一点感受", text: $note)
                    PrimaryButton(title: "保存这一天的记录", action: saveRecord)
                    Text("保存会替换该日记录；填 0 可以清除。暂停时停止提醒，已有记录仍保留。").font(.caption2).foregroundStyle(Palette.muted)
                }.appCard()
                if let error { ErrorBanner(message: error) }
                VStack(alignment: .leading, spacing: 12) { SectionLabel(title: "打卡记录"); let records = entries.filter { $0.habitID == habit.id }.sorted { $0.date > $1.date }; if records.isEmpty { Text("每一次开始，都值得被看见").font(.subheadline).foregroundStyle(Palette.muted) }; ForEach(Array(records.prefix(30))) { entry in HStack { VStack(alignment: .leading, spacing: 4) { Text(entry.date.formatted(date: .abbreviated, time: .omitted)); if !entry.note.isEmpty { Text(entry.note).font(.caption).foregroundStyle(Palette.muted) } }; Spacer(); Text("\(entry.value.formatted()) \(habit.unit)").foregroundStyle(Color(hex: habit.colorHex)) }.font(.subheadline) } }.appCard()
            }.padding(20)
        }.pageBackground().navigationTitle("习惯详情").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { Menu { Button("编辑") { editing = true }; Button(habit.isPaused ? "恢复" : "暂停") { HabitMath.togglePause(habit); persist() }; Button(habit.isArchived ? "取消归档" : "归档") { habit.isArchived.toggle(); persist() }; Button("删除习惯", role: .destructive) { confirmDelete = true } } label: { Image(systemName: "ellipsis") } } }
            .sheet(isPresented: $editing) { HabitEditorView(habit: habit) }
            .sheet(isPresented: $showLinkedComposer) { EventComposerView(linkedHabit: habit) }
            .sheet(item: $selectedLinkedEvent) { event in EventDetailView(event: event, occurrenceStart: upcomingStart(for: event)) }
            .alert("删除习惯和所有打卡记录？", isPresented: $confirmDelete) { Button("取消", role: .cancel) {}; Button("删除", role: .destructive) { for entry in entries where entry.habitID == habit.id { context.delete(entry) }; for event in linkedEvents { event.linkedHabitID = nil }; context.delete(habit); persist(); dismiss() } } message: { Text("已关联日程仍然保留，并解除习惯关联。") }
            .onAppear { value = HabitMath.value(for: habit.id, on: date, entries: entries, calendar: settings.calendar); note = entries.first { $0.habitID == habit.id && settings.calendar.isDate($0.date, inSameDayAs: date) }?.note ?? "" }
            .onChange(of: date) { _, day in value = HabitMath.value(for: habit.id, on: day, entries: entries, calendar: settings.calendar); note = entries.first { $0.habitID == habit.id && settings.calendar.isDate($0.date, inSameDayAs: day) }?.note ?? "" }
    }
    private func statistic(_ title: String, value: String) -> some View { VStack(spacing: 7) { Text(value).font(.system(size: 21, weight: .semibold)).foregroundStyle(Color(hex: habit.colorHex)); Text(title).font(.system(size: 10)).foregroundStyle(Palette.muted) } }
    private var linkedEventCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { SectionLabel(title: "关联日程", detail: "\(linkedEvents.count) 项"); Button("安排时间", systemImage: "calendar.badge.plus") { showLinkedComposer = true }.font(.system(size: 12)) }
            if linkedEvents.isEmpty { Text("为这个习惯留一点时间，可在日历中查看与编辑。").font(.system(size: 12)).foregroundStyle(Palette.muted) }
            ForEach(linkedEvents) { event in Button { selectedLinkedEvent = event } label: { HStack(spacing: 10) { Image(systemName: event.symbol).foregroundStyle(Color(hex: event.colorHex)); VStack(alignment: .leading, spacing: 5) { Text(event.title).font(.system(size: 14)).foregroundStyle(.primary); Text(settings.calendarText(upcomingStart(for: event), format: "M月d日 HH:mm") + (event.recurrence == "none" ? "" : " · \(CalendarEngine.recurrenceLabel(event))")).font(.system(size: 10)).foregroundStyle(Palette.muted) }; Spacer(); Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(Palette.muted) } }.buttonStyle(.plain) }
            Text("关联日程用于安排时间；完成日程后仍需手动记录习惯数量，避免重复打卡。").font(.caption2).foregroundStyle(Palette.muted)
        }.appCard()
    }
    private func upcomingStart(for event: CalendarEvent) -> Date {
        guard event.recurrence != "none" else { return event.startAt }
        let now = Date(), end = settings.calendar.date(byAdding: .year, value: 1, to: now) ?? now
        return CalendarEngine.occurrences(events: [event], from: now, to: end, calendar: settings.calendar).first?.start ?? event.startAt
    }
    private func saveRecord() { guard value.isFinite && value >= 0 else { error = "请输入大于或等于 0 的数值"; return }; for entry in entries where entry.habitID == habit.id && settings.calendar.isDate(entry.date, inSameDayAs: date) { context.delete(entry) }; if value > 0 { let entry = HabitEntry(habitID: habit.id, date: date, value: value); entry.note = note; context.insert(entry) }; persist() }
    private func persist() { do { try DataStore.save(context: context); error = nil; Task { await NotificationService.shared.reschedule(context: context) } } catch { self.error = error.localizedDescription } }
}

private struct HabitEditorView: View {
    var habit: Habit?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @State private var loaded = false
    @State private var title = ""
    @State private var symbol = "drop.fill"
    @State private var color = "55CBB3"
    @State private var target = 1.0
    @State private var frequency = "daily"
    @State private var weeklyTarget = 3
    @State private var unit = "次"
    @State private var weekdays: Set<Int> = Set(1...7)
    @State private var reminder = false
    @State private var time = Calendar.current.date(from: DateComponents(hour: 20)) ?? Date()
    @State private var error: String?
    private let symbols = ["drop.fill", "book.fill", "figure.run", "bed.double.fill", "sun.max.fill", "heart.fill", "pencil", "leaf.fill"]
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("习惯名称", text: $title); Picker("图标", selection: $symbol) { ForEach(symbols, id: \.self) { Image(systemName: $0).tag($0) } }; ColorPickerRow(hex: $color) }
                Section("目标与频率") {
                    Picker("目标周期", selection: $frequency) { Text("每日目标").tag("daily"); Text("每周累计").tag("weekly") }.pickerStyle(.segmented)
                    if frequency == "weekly" { HStack { Text("每周累计数值"); Spacer(); TextField("3", value: $weeklyTarget, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 100) }; Text("例如每周健身 3 次、阅读 150 分钟。同一天可以累计多条记录。").font(.caption).foregroundStyle(.secondary) }
                    else { HStack { Text("每天目标数值"); Spacer(); TextField("1", value: $target, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100) } }
                    TextField("单位，如 次、毫升、页、分钟", text: $unit)
                    if habit != nil { Text("修改频率或目标后，统计将按当前规则重新计算；原始打卡数量和备注保留。").font(.caption).foregroundStyle(.secondary) }
                }
                Section(frequency == "weekly" ? "在哪些日子提醒" : "在哪些日子坚持") {
                    HStack { ForEach(1...7, id: \.self) { weekday in Button { if weekdays.contains(weekday) { weekdays.remove(weekday) } else { weekdays.insert(weekday) } } label: { Text(["日","一","二","三","四","五","六"][weekday-1]).font(.system(size: 13)).frame(maxWidth: .infinity).frame(height: 38).background(weekdays.contains(weekday) ? Color(hex: color) : Color(hex: color).opacity(0.08), in: Circle()).foregroundStyle(weekdays.contains(weekday) ? .white : .secondary) }.buttonStyle(.plain) } }
                }
                Section("温柔提醒") { Toggle("打卡提醒", isOn: $reminder); if reminder { DatePicker("提醒时间", selection: $time, displayedComponents: .hourAndMinute).environment(\.timeZone, settings.calendar.timeZone); Text(frequency == "weekly" ? "只在选中的日子提醒；本周达标或暂停豁免后不再提醒。记录不限这些日子。" : "仅在选中的日子提醒；需要允许系统通知。").font(.caption).foregroundStyle(.secondary) } }
                if let error { ErrorBanner(message: error) }
            }.navigationTitle(habit == nil ? "新建习惯" : "编辑习惯").navigationBarTitleDisplayMode(.inline).scrollContentBackground(.hidden).pageBackground().toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("保存", action: save).fontWeight(.semibold) } }
        }.onAppear { guard !loaded else { return }; loaded = true; if let habit { title = habit.title; symbol = habit.symbol; color = habit.colorHex; target = habit.targetValue; frequency = habit.frequency; weeklyTarget = habit.weeklyTarget; unit = habit.unit; weekdays = Set(habit.weekdays); reminder = habit.reminderEnabled; time = settings.calendar.date(bySettingHour: habit.reminderHour, minute: habit.reminderMinute, second: 0, of: Date()) ?? Date() } else { time = settings.calendar.date(bySettingHour: 20, minute: 0, second: 0, of: Date()) ?? Date() } }
    }
    private func save() {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { error = "请填写习惯名称"; return }; guard (frequency == "weekly" ? (1...1_000_000).contains(weeklyTarget) : (target.isFinite && target > 0)) else { error = "目标必须大于 0，周目标不能超过 1000000"; return }; guard !weekdays.isEmpty || (frequency == "weekly" && !reminder) else { error = "请至少选择一个坚持日或提醒日"; return }
        let item = habit ?? Habit(title: title); if habit == nil { context.insert(item) }; item.title = title; item.symbol = symbol; item.colorHex = color; item.targetValue = target; item.frequency = frequency; item.weeklyTarget = weeklyTarget; item.unit = unit.isEmpty ? "次" : unit; item.weekdays = weekdays.sorted(); item.reminderEnabled = reminder; item.reminderHour = settings.calendar.component(.hour, from: time); item.reminderMinute = settings.calendar.component(.minute, from: time)
        do { try DataStore.save(context: context); Task { await NotificationService.shared.reschedule(context: context, requestPermissionIfNeeded: reminder) }; dismiss() } catch { self.error = error.localizedDescription }
    }
}
