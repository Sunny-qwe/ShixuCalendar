import SwiftUI
import SwiftData
import Combine
import AudioToolbox

@MainActor final class FocusTimerState: ObservableObject {
    static let shared = FocusTimerState()
    @Published var phase = "focus"
    @Published var isRunning = false
    @Published var remaining: TimeInterval = 1500
    @Published var planned: TimeInterval = 1500
    @Published var accumulated: TimeInterval = 0
    @Published var taskID: UUID?
    @Published var completedCycles = 0
    private(set) var firstStart: Date?
    private(set) var segmentStart: Date?
    private(set) var deadline: Date?
    private(set) var activeIntervals: [Date] = []
    private let d: UserDefaults
    var hasStarted: Bool { firstStart != nil }
    var elapsed: TimeInterval { accumulated + (isRunning ? max(0, min(planned - accumulated, Date().timeIntervalSince(segmentStart ?? Date()))) : 0) }
    var expired: Bool { isRunning && (deadline ?? .distantFuture) <= Date() }
    init(defaults: UserDefaults = .standard) {
        d = defaults
        phase = d.string(forKey: "focus.phase") ?? "focus"; isRunning = d.bool(forKey: "focus.running"); planned = d.object(forKey: "focus.planned") as? Double ?? Double(AppSettings.shared.focusMinutes * 60); accumulated = d.double(forKey: "focus.accumulated"); taskID = d.string(forKey: "focus.task").flatMap(UUID.init(uuidString:)); completedCycles = d.integer(forKey: "focus.cycles"); firstStart = d.object(forKey: "focus.first") as? Date; segmentStart = d.object(forKey: "focus.segment") as? Date; deadline = d.object(forKey: "focus.deadline") as? Date; activeIntervals = d.array(forKey: "focus.intervals") as? [Date] ?? []; remaining = max(0, planned - accumulated); refresh()
    }
    func configure(phase: String, minutes: Int) { guard !hasStarted else { return }; self.phase = phase; planned = Double(max(1, minutes) * 60); remaining = planned; persist() }
    func start() {
        guard !isRunning else { return }; let now = Date(); if firstStart == nil { firstStart = now }; segmentStart = now; activeIntervals.append(now); deadline = now.addingTimeInterval(max(0, planned - accumulated)); isRunning = true; refresh(); persist()
        if let deadline { Task { await NotificationService.shared.scheduleFocus(end: deadline, title: phase == "focus" ? "专注完成，休息一下吧" : "休息结束，准备好了吗？") } }
    }
    func pause() { guard isRunning else { return }; let endedAt = min(Date(), deadline ?? Date()); accumulated = min(planned, elapsed); activeIntervals.append(endedAt); isRunning = false; segmentStart = nil; deadline = nil; remaining = max(0, planned - accumulated); persist(); NotificationService.shared.cancelFocus() }
    func refresh() { remaining = isRunning ? max(0, (deadline ?? Date()).timeIntervalSinceNow) : max(0, planned - accumulated) }
    func reset(nextPhase: String, minutes: Int) { isRunning = false; firstStart = nil; segmentStart = nil; deadline = nil; activeIntervals = []; accumulated = 0; taskID = nil; phase = nextPhase; planned = Double(max(1, minutes) * 60); remaining = planned; persist(); NotificationService.shared.cancelFocus() }
    func reconcile(context: ModelContext) throws { refresh(); if expired { try finish(context: context, completed: true) } }
    func finish(context: ModelContext, completed: Bool) throws {
        let duration = min(planned, elapsed), endedAt = completed ? min(Date(), deadline ?? Date()) : Date()
        var inserted: [FocusSession] = []
        let existing = try context.fetch(FetchDescriptor<FocusSession>())
        let linked = try context.fetch(FetchDescriptor<TodoItem>()).first { $0.id == taskID && $0.deletedAt == nil }
        let previousMinutes = linked?.actualMinutes ?? 0
        if duration >= 1, firstStart != nil {
            var intervals = activeIntervals
            if isRunning { intervals.append(endedAt) }
            guard intervals.count.isMultiple(of: 2) else { throw CocoaError(.coderInvalidValue) }
            for index in stride(from: 0, to: intervals.count, by: 2) where intervals[index + 1] > intervals[index] {
                if existing.contains(where: { $0.taskID == taskID && abs($0.startAt.timeIntervalSince(intervals[index])) < 0.01 && abs($0.endAt.timeIntervalSince(intervals[index + 1])) < 0.01 }) { continue }
                let session = FocusSession(startAt: intervals[index], endAt: intervals[index + 1], taskID: taskID, kind: phase == "focus" ? "focus" : "break"); context.insert(session); inserted.append(session)
            }
            if phase == "focus", let linked { linked.actualMinutes += Int(inserted.reduce(0) { $0 + $1.durationMinutes }); linked.updatedAt = Date() }
            do { try context.save() } catch { for session in inserted { context.delete(session) }; linked?.actualMinutes = previousMinutes; throw error }
        }
        let wasFocus = phase == "focus"
        if completed && wasFocus { completedCycles += 1 }
        let next = completed && wasFocus ? (completedCycles.isMultiple(of: 4) ? "longBreak" : "break") : "focus"
        let settings = AppSettings.shared
        reset(nextPhase: next, minutes: next == "focus" ? settings.focusMinutes : (next == "break" ? settings.breakMinutes : settings.longBreakMinutes))
        WidgetBridge.update(context: context)
    }
    func persist() { d.set(phase, forKey: "focus.phase"); d.set(isRunning, forKey: "focus.running"); d.set(planned, forKey: "focus.planned"); d.set(accumulated, forKey: "focus.accumulated"); d.set(taskID?.uuidString, forKey: "focus.task"); d.set(completedCycles, forKey: "focus.cycles"); d.set(firstStart, forKey: "focus.first"); d.set(segmentStart, forKey: "focus.segment"); d.set(deadline, forKey: "focus.deadline"); d.set(activeIntervals, forKey: "focus.intervals") }
}

struct FocusHubView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var timer = FocusTimerState.shared
    @Query(sort: \TodoItem.createdAt) private var tasks: [TodoItem]
    @Query(sort: \FocusSession.startAt, order: .reverse) private var sessions: [FocusSession]
    @State private var showSettings = false
    @State private var showManual = false
    @State private var confirmEnd = false
    @State private var error: String?
    @State private var completion = false
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var todayMinutes: Int { let start = settings.calendar.startOfDay(for: Date()); let end = settings.calendar.date(byAdding: .day, value: 1, to: start)!; return Int(sessions.reduce(0) { $0 + StatisticsMath.focusMinutes($1, from: start, to: end) }) }
    private var activeTasks: [TodoItem] { tasks.filter { !$0.isCompleted && $0.deletedAt == nil && $0.parentID == nil && $0.status != "cancelled" } }
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack(spacing: 10) { hubLink("习惯打卡", symbol: "leaf.fill", color: Palette.green, destination: HabitsView()); hubLink("目标项目", symbol: "flag.fill", color: Palette.purple, destination: GoalsView()); hubLink("时间统计", symbol: "chart.bar.fill", color: Palette.blue, destination: StatisticsView()) }
                NavigationLink { OfflinePlanningView().toolbar(.visible, for: .navigationBar) } label: { HStack(spacing: 11) { Image(systemName: "sparkles").foregroundStyle(Palette.purple); VStack(alignment: .leading, spacing: 4) { Text("智能规划，让每一步更从容").font(.system(size: 13, weight: .medium)).foregroundStyle(.primary); Text("本机规则 · 空闲时间 · 任务拆解").font(.system(size: 10)).foregroundStyle(Palette.muted) }; Spacer(); Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(Palette.muted) }.appCard(padding: 14) }
                HStack(spacing: 7) { phaseButton("专注", phase: "focus", minutes: settings.focusMinutes); phaseButton("短休息", phase: "break", minutes: settings.breakMinutes); phaseButton("长休息", phase: "longBreak", minutes: settings.longBreakMinutes) }.padding(5).background(Palette.purple.opacity(0.08), in: Capsule())
                VStack(spacing: 24) {
                    ZStack {
                        Circle().stroke(settings.accent.opacity(0.08), lineWidth: 9)
                        Circle().trim(from: 0, to: max(0, min(1, 1 - timer.remaining / max(1, timer.planned)))).stroke(settings.accent.gradient, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
                        VStack(spacing: 12) {
                            Text(String(format: "%02d:%02d", Int(ceil(timer.remaining)) / 60, Int(ceil(timer.remaining)) % 60)).font(.system(size: 56, weight: .light, design: .rounded)).monospacedDigit()
                            Text(timer.phase == "focus" ? (timer.isRunning ? "此刻，只专注于一件事" : "把时间，交给热爱的事") : "放松一下，让思绪呼吸").font(.system(size: 12)).foregroundStyle(Palette.muted)
                        }
                    }.frame(width: 258, height: 258).padding(.top, 14)
                    Picker("关联待办", selection: $timer.taskID) { Text("自由专注，不关联待办").tag(nil as UUID?); ForEach(activeTasks) { Text($0.title).tag(Optional($0.id)) } }.disabled(timer.hasStarted).tint(Palette.muted).onChange(of: timer.taskID) { _, _ in timer.persist() }
                    HStack(spacing: 12) {
                        if timer.hasStarted { Button { confirmEnd = true } label: { Image(systemName: "stop.fill").font(.system(size: 15)).frame(width: 52, height: 52).background(Palette.muted.opacity(0.1), in: Circle()) }.foregroundStyle(Palette.muted).accessibilityLabel("结束并保存") }
                        PrimaryButton(title: timer.isRunning ? "暂停专注" : (timer.hasStarted ? "继续" : (timer.phase == "focus" ? "开始专注" : "开始休息"))) { if timer.isRunning { timer.pause() } else { timer.start() } }
                    }
                    HStack { Label("今日 \(todayMinutes) 分钟", systemImage: "clock"); Spacer(); Label("已完成 \(timer.completedCycles) 个番茄", systemImage: "checkmark.seal") }.font(.system(size: 11)).foregroundStyle(Palette.muted)
                }.appCard(padding: 22)
                if let error { ErrorBanner(message: error) }
                VStack(alignment: .leading, spacing: 15) {
                    HStack { SectionLabel(title: "专注足迹"); Button("补记") { showManual = true }.font(.system(size: 12)) }
                    if sessions.filter({ $0.kind != "break" }).isEmpty { EmptyState(symbol: "hourglass", title: "你的每一分钟，都有意义", message: "完成专注后，记录会保存在这里") }
                    ForEach(Array(sessions.filter { $0.kind != "break" }.prefix(12))) { session in
                        HStack { Image(systemName: session.kind == "manual" ? "pencil.circle" : "timer").foregroundStyle(settings.accent); VStack(alignment: .leading, spacing: 4) { Text(session.taskID.flatMap { id in tasks.first { $0.id == id }?.title } ?? "自由专注").font(.system(size: 14)); Text(session.startAt.formatted(.dateTime.month().day().hour().minute())).font(.system(size: 11)).foregroundStyle(Palette.muted) }; Spacer(); Text("\(Int(session.durationMinutes)) 分钟").font(.system(size: 14, weight: .medium)).foregroundStyle(settings.accent) }
                    }
                }.appCard()
            }.padding(20)
        }.pageBackground().navigationTitle("专注").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("专注设置") } }
            .sheet(isPresented: $showSettings) { focusSettings }
            .sheet(isPresented: $showManual) { ManualTimeEntryView() }
            .alert("结束这一轮？", isPresented: $confirmEnd) { Button("继续专注", role: .cancel) {}; Button("结束并记录") { finish(completed: false) } } message: { Text("已投入的有效时间会记录到统计中。") }
            .alert("做得很好", isPresented: $completion) { Button("继续") {} } message: { Text(timer.phase == "focus" ? "休息结束，开始下一段专注吧。" : "这一轮专注已记录，给自己一点休息时间。") }
            .onReceive(clock) { _ in update() }.onAppear(perform: update).onChange(of: scenePhase) { _, phase in if phase == .active { update() } else { timer.persist() } }
    }
    private func hubLink<Destination: View>(_ title: String, symbol: String, color: Color, destination: Destination) -> some View {
        NavigationLink { destination.toolbar(.visible, for: .navigationBar) } label: { VStack(spacing: 8) { Image(systemName: symbol).font(.system(size: 19)).foregroundStyle(color); Text(title).font(.system(size: 11)).foregroundStyle(Palette.muted) }.frame(maxWidth: .infinity).padding(.vertical, 13).appCard(padding: 0) }
    }
    private func phaseButton(_ title: String, phase: String, minutes: Int) -> some View { Button { timer.configure(phase: phase, minutes: minutes) } label: { Text(title).font(.system(size: 13, weight: timer.phase == phase ? .semibold : .regular)).foregroundStyle(timer.phase == phase ? settings.accent : Palette.muted).frame(maxWidth: .infinity).padding(.vertical, 9).background(timer.phase == phase ? Color(uiColor: .secondarySystemGroupedBackground) : .clear, in: Capsule()) }.disabled(timer.hasStarted) }
    private var focusSettings: some View {
        NavigationStack { Form { Section("节奏由你决定") { Stepper("专注 \(settings.focusMinutes) 分钟", value: $settings.focusMinutes, in: 1...180); Stepper("短休息 \(settings.breakMinutes) 分钟", value: $settings.breakMinutes, in: 1...60); Stepper("长休息 \(settings.longBreakMinutes) 分钟", value: $settings.longBreakMinutes, in: 1...90); Text("每完成 4 个番茄安排一次长休息。新时长从下一轮生效。").font(.caption).foregroundStyle(.secondary) }; Section { Text("锁屏和后台仍按真实结束时间计时。结束提醒使用系统通知；系统专注模式需在控制中心手动开启。").font(.footnote).foregroundStyle(.secondary) } }.navigationTitle("专注设置").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { if !timer.hasStarted { timer.configure(phase: timer.phase, minutes: timer.phase == "focus" ? settings.focusMinutes : (timer.phase == "break" ? settings.breakMinutes : settings.longBreakMinutes)) }; showSettings = false } } } }
    }
    private func update() { timer.refresh(); if timer.expired { finish(completed: true) } }
    private func finish(completed: Bool) {
        do { try timer.finish(context: context, completed: completed); error = nil; if completed { AudioServicesPlaySystemSound(1007); completion = true } }
        catch { self.error = "专注记录保存失败：\(error.localizedDescription)" }
    }
}

private struct ManualTimeEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var tasks: [TodoItem]
    @State private var taskID: UUID?
    @State private var start = Date().addingTimeInterval(-25 * 60)
    @State private var minutes = 25
    @State private var error: String?
    var body: some View {
        NavigationStack { Form { Picker("关联待办", selection: $taskID) { Text("自由时间").tag(nil as UUID?); ForEach(tasks.filter { $0.deletedAt == nil && $0.parentID == nil }) { Text($0.title).tag(Optional($0.id)) } }; DatePicker("开始时间", selection: $start, in: ...Date()); Stepper("投入 \(minutes) 分钟", value: $minutes, in: 1...1440); if let error { ErrorBanner(message: error) } }.navigationTitle("手动记录时间").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("保存", action: save) } } }
    }
    private func save() {
        let end = start.addingTimeInterval(Double(minutes) * 60)
        guard end <= Date() else { error = "结束时间不能晚于现在，请调整开始时间"; return }
        let session = FocusSession(startAt: start, endAt: end, taskID: taskID, kind: "manual")
        let task = tasks.first { $0.id == taskID && $0.deletedAt == nil }
        let previousMinutes = task?.actualMinutes ?? 0, previousUpdate = task?.updatedAt
        context.insert(session)
        task?.actualMinutes += minutes; task?.updatedAt = Date()
        do { try context.save(); WidgetBridge.update(context: context); dismiss() }
        catch { context.delete(session); task?.actualMinutes = previousMinutes; if let previousUpdate { task?.updatedAt = previousUpdate }; self.error = error.localizedDescription }
    }
}
