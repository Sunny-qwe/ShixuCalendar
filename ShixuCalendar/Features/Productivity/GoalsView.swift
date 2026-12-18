import SwiftUI
import SwiftData

struct GoalsView: View {
    @Query(sort: \Goal.dueAt) private var goals: [Goal]
    @Query private var tasks: [TodoItem]
    @Query private var milestones: [Milestone]
    @State private var editor = false
    @State private var archived = false
    @State private var projectsOnly = false
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack { Text("每一个远方，都从今天出发").font(.system(size: 21, weight: .semibold)); Spacer() }.padding(.vertical, 10)
                HStack { Picker("类型", selection: $projectsOnly) { Text("全部目标").tag(false); Text("项目").tag(true) }.pickerStyle(.segmented); Button(archived ? "进行中" : "已归档") { archived.toggle() }.font(.caption).padding(.leading, 8) }
                let visible = goals.filter { (archived ? $0.status == "archived" : $0.status != "archived") && (!projectsOnly || $0.isProject) }
                if visible.isEmpty { EmptyState(symbol: "flag", title: "把想去的远方，写下来", message: "设定目标，再拆成一个个可以完成的小步骤").appCard() }
                ForEach(visible) { goal in
                    NavigationLink { GoalDetailView(goal: goal) } label: {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack { Image(systemName: goal.isProject ? "folder.fill" : "flag.fill").foregroundStyle(Color(hex: goal.colorHex)); Text(goal.title).font(.system(size: 18, weight: .semibold)).foregroundStyle(.primary); Spacer(); if goal.status == "completed" { Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.green) } else { Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.muted) } }
                            if !goal.notes.isEmpty { Text(goal.notes).lineLimit(2).font(.system(size: 13)).foregroundStyle(Palette.muted) }
                            ProgressView(value: min(1, max(0, goal.progress))).tint(Color(hex: goal.colorHex))
                            HStack { Text("\(Int(goal.progress * 100))% 已完成"); Spacer(); Text("截止 \(goal.dueAt.formatted(date: .abbreviated, time: .omitted))") }.font(.system(size: 11)).foregroundStyle(Palette.muted)
                            let linked = tasks.filter { $0.goalID == goal.id && $0.deletedAt == nil && $0.parentID == nil }
                            let steps = milestones.filter { $0.goalID == goal.id }
                            HStack(spacing: 12) { Label("\(linked.filter(\.isCompleted).count)/\(linked.count) 待办", systemImage: "checklist"); Label("\(steps.filter(\.isCompleted).count)/\(steps.count) 里程碑", systemImage: "flag") }.font(.system(size: 11)).foregroundStyle(Color(hex: goal.colorHex))
                        }.appCard()
                    }.buttonStyle(.plain)
                }
            }.padding(20)
        }.pageBackground().navigationTitle("目标与项目").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { AddButton { editor = true } } }.sheet(isPresented: $editor) { GoalEditorView() }
    }
}

struct GoalDetailView: View {
    let goal: Goal
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @Query private var milestones: [Milestone]
    @Query private var tasks: [TodoItem]
    @Query private var events: [CalendarEvent]
    @State private var editor = false
    @State private var newStep = ""
    @State private var stepDate = Date()
    @State private var newTask = ""
    @State private var review = ""
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var editTask: TodoItem?
    @State private var taskSheet = false
    @State private var attachmentPreview: AttachmentPreview?
    private var steps: [Milestone] { milestones.filter { $0.goalID == goal.id }.sorted { $0.dueAt < $1.dueAt } }
    private var linked: [TodoItem] { tasks.filter { $0.goalID == goal.id && $0.deletedAt == nil && $0.parentID == nil }.sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) } }
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 15) {
                    Label(goal.title, systemImage: goal.isProject ? "folder.fill" : "flag.fill").font(.title2.weight(.bold)).foregroundStyle(Color(hex: goal.colorHex))
                    if !goal.notes.isEmpty { Text(goal.notes).font(.subheadline).foregroundStyle(Palette.muted) }
                    HStack { Text(goal.startAt.formatted(date: .abbreviated, time: .omitted)); Image(systemName: "arrow.right"); Text(goal.dueAt.formatted(date: .abbreviated, time: .omitted)) }.font(.caption).foregroundStyle(Palette.muted)
                    if goal.isProject { Label("负责人：\(goal.owner)", systemImage: "person").font(.caption).foregroundStyle(Palette.muted) }
                    HStack { Text("当前进度"); Spacer(); Text("\(Int(goal.progress * 100))%").foregroundStyle(Color(hex: goal.colorHex)) }.font(.subheadline)
                    Slider(value: Binding(get: { goal.progress }, set: { goal.progress = $0 }), in: 0...1, step: 0.01, onEditingChanged: { if !$0 { save() } }).tint(Color(hex: goal.colorHex)).accessibilityLabel("目标进度")
                    Button("根据里程碑和任务更新进度") { recalculate() }.font(.caption)
                    if goal.status == "completed" { Label("目标已完成", systemImage: "checkmark.seal.fill").foregroundStyle(Palette.green).font(.subheadline) }
                }.appCard()
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "里程碑", detail: "\(steps.filter(\.isCompleted).count)/\(steps.count)")
                    ForEach(steps) { step in
                        HStack(alignment: .top) { Button { step.isCompleted.toggle(); recalculate() } label: { Image(systemName: step.isCompleted ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(step.isCompleted ? Color(hex: goal.colorHex) : Palette.muted) }; VStack(alignment: .leading, spacing: 4) { Text(step.title).strikethrough(step.isCompleted).font(.system(size: 14)); Text(step.dueAt.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(Palette.muted) }; Spacer() }.contextMenu { Button("删除里程碑", role: .destructive) { context.delete(step); save(); recalculate() } }
                    }
                    TextField("添加一个小里程碑", text: $newStep)
                    DatePicker("计划完成", selection: $stepDate, displayedComponents: .date).font(.subheadline)
                    Button("添加里程碑", systemImage: "plus") { let title = newStep.trimmingCharacters(in: .whitespacesAndNewlines); guard !title.isEmpty else { return }; context.insert(Milestone(goalID: goal.id, title: title, dueAt: stepDate)); newStep = ""; save(requestPermission: settings.goalReminders) }.font(.subheadline)
                }.appCard()
                VStack(alignment: .leading, spacing: 14) {
                    SectionLabel(title: "行动清单", detail: "\(linked.filter(\.isCompleted).count)/\(linked.count)")
                    ForEach(linked) { task in HStack { Button { do { try DataStore.toggleTask(task, context: context); recalculate() } catch { self.error = error.localizedDescription } } label: { Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(task.isCompleted ? Palette.green : Palette.muted) }; Button { editTask = task; taskSheet = true } label: { Text(task.title).font(.system(size: 14)).strikethrough(task.isCompleted).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading) } } }
                    HStack { TextField("把目标变成下一步行动", text: $newTask); Button { let title = newTask.trimmingCharacters(in: .whitespacesAndNewlines); guard !title.isEmpty else { return }; let task = TodoItem(title: title, dueAt: goal.dueAt); task.goalID = goal.id; context.insert(task); newTask = ""; save() } label: { Image(systemName: "plus.circle.fill") } }
                }.appCard()
                if goal.isProject { projectCalendar }
                if !goal.attachmentPaths.isEmpty {
                    VStack(alignment: .leading, spacing: 12) { SectionLabel(title: goal.isProject ? "项目附件" : "目标附件"); ForEach(goal.attachmentPaths, id: \.self) { path in Button { if let url = AttachmentStore.url(for: path) { attachmentPreview = AttachmentPreview(url: url) } else { error = "附件文件已不可用，可在编辑中移除并重新导入。" } } label: { Label(AttachmentStore.name(for: path), systemImage: "paperclip").font(.system(size: 13)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading) } } }.appCard()
                }
                VStack(alignment: .leading, spacing: 14) { SectionLabel(title: "目标复盘"); TextField("哪些事情做得好？下一次会怎样改进？", text: $review, axis: .vertical).lineLimit(4...8).font(.subheadline); Button("保存复盘") { goal.review = review; save() }.font(.subheadline); if goal.status != "completed" { PrimaryButton(title: "完成目标") { goal.progress = 1; goal.status = "completed"; goal.review = review.isEmpty ? "完成于 \(Date().formatted(date: .long, time: .omitted))。共完成 \(linked.filter(\.isCompleted).count) 个任务、\(steps.filter(\.isCompleted).count) 个里程碑。" : review; self.review = goal.review; save() } } }.appCard()
                if let error { ErrorBanner(message: error) }
            }.padding(20)
        }.pageBackground().navigationTitle(goal.isProject ? "项目详情" : "目标详情").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { Menu { Button("编辑") { editor = true }; Button(goal.status == "archived" ? "重新激活" : "归档") { goal.status = goal.status == "archived" ? "active" : "archived"; save() }; Button("删除", role: .destructive) { confirmDelete = true } } label: { Image(systemName: "ellipsis") } } }
            .sheet(isPresented: $editor) { GoalEditorView(goal: goal) }.sheet(isPresented: $taskSheet) { TaskEditorView(task: editTask) }
            .sheet(item: $attachmentPreview) { selected in AttachmentPreviewView(url: selected.url).ignoresSafeArea(edges: .bottom) }
            .alert("删除目标？", isPresented: $confirmDelete) { Button("取消", role: .cancel) {}; Button("删除", role: .destructive, action: deleteGoal) } message: { Text("里程碑将删除，已关联的待办仍然保留。") }
            .onAppear { review = goal.review; stepDate = goal.dueAt }
    }
    private var projectCalendar: some View {
        let ids = Set(linked.map(\.id))
        let related = events.filter { $0.deletedAt == nil && $0.linkedTaskID.map(ids.contains) == true }.sorted { $0.startAt < $1.startAt }
        return VStack(alignment: .leading, spacing: 12) { SectionLabel(title: "项目日历"); if related.isEmpty { Text("在待办中将项目任务转换为日程后，会显示在这里。").font(.caption).foregroundStyle(Palette.muted) }; ForEach(related) { event in HStack { Text(event.startAt.formatted(.dateTime.month().day().hour().minute())).font(.caption).foregroundStyle(Palette.muted); Text(event.title).font(.subheadline); Spacer() } } }.appCard()
    }
    private func recalculate() { let total = steps.count + linked.count; goal.progress = total == 0 ? goal.progress : Double(steps.filter(\.isCompleted).count + linked.filter(\.isCompleted).count) / Double(total); if goal.progress >= 1 { goal.status = "completed" } else if goal.status == "completed" { goal.status = "active" }; save() }
    private func save(requestPermission: Bool = false) { do { try DataStore.save(context: context); error = nil; Task { await NotificationService.shared.reschedule(context: context, requestPermissionIfNeeded: requestPermission) } } catch { self.error = error.localizedDescription } }
    private func deleteGoal() {
        let paths = goal.attachmentPaths
        for step in steps { context.delete(step) }
        for task in tasks where task.goalID == goal.id { task.goalID = nil }
        context.delete(goal)
        do { try DataStore.save(context: context); AttachmentStore.removeIfUnreferenced(paths, context: context); dismiss() }
        catch { self.error = error.localizedDescription }
    }
}

private struct GoalEditorView: View {
    var goal: Goal? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @State private var title = ""
    @State private var notes = ""
    @State private var start = Date()
    @State private var due = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
    @State private var project = false
    @State private var owner = "我"
    @State private var color = "A58BFF"
    @State private var loaded = false
    @State private var error: String?
    @State private var period = "custom"
    @State private var attachments: [String] = []
    @State private var importedAttachments: [String] = []
    @State private var originalAttachments: [String] = []
    @State private var committed = false
    var body: some View {
        NavigationStack { Form { Section { TextField("给目标起个名字", text: $title); TextField("为什么想实现它？", text: $notes, axis: .vertical).lineLimit(3...6); Toggle("作为项目管理", isOn: $project); if project { TextField("负责人", text: $owner) }; ColorPickerRow(hex: $color) }; Section("时间范围") {
            Picker("快捷范围", selection: $period) { Text("年度").tag("year"); Text("季度").tag("quarter"); Text("月度").tag("month"); Text("自定义").tag("custom") }.onChange(of: period) { _, value in applyPeriod(value) }
            DatePicker("开始", selection: $start, displayedComponents: .date).environment(\.timeZone, settings.calendar.timeZone); DatePicker("截止", selection: $due, displayedComponents: .date).environment(\.timeZone, settings.calendar.timeZone)
        }; Section("附件") { AttachmentEditor(paths: $attachments, importedPaths: $importedAttachments) }; if let error { ErrorBanner(message: error) } }.navigationTitle(goal == nil ? "新建目标" : "编辑目标").navigationBarTitleDisplayMode(.inline).scrollContentBackground(.hidden).pageBackground().toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("保存", action: save) } } }.onAppear { guard !loaded else { return }; loaded = true; if let goal { title = goal.title; notes = goal.notes; start = goal.startAt; due = goal.dueAt; project = goal.isProject; owner = goal.owner; color = goal.colorHex; attachments = goal.attachmentPaths; originalAttachments = goal.attachmentPaths } }.onDisappear { if !committed { AttachmentStore.remove(importedAttachments) } }
    }
    private func applyPeriod(_ value: String) {
        let component: Calendar.Component
        switch value { case "year": component = .year; case "quarter": component = .quarter; case "month": component = .month; default: return }
        if let interval = settings.calendar.dateInterval(of: component, for: Date()) { start = interval.start; due = interval.end.addingTimeInterval(-1) }
    }
    private func save() { guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { error = "请填写目标名称"; return }; guard due >= start else { error = "截止日期需要晚于开始日期"; return }; let item = goal ?? Goal(title: title, dueAt: due, colorHex: color); if goal == nil { context.insert(item) }; item.title = title; item.notes = notes; item.attachmentPaths = attachments; item.startAt = start; item.dueAt = due; item.isProject = project; item.owner = owner; item.colorHex = color; do { try DataStore.save(context: context); committed = true; AttachmentStore.removeIfUnreferenced(originalAttachments + importedAttachments, context: context); Task { await NotificationService.shared.reschedule(context: context, requestPermissionIfNeeded: settings.goalReminders) }; dismiss() } catch { self.error = error.localizedDescription } }
}
