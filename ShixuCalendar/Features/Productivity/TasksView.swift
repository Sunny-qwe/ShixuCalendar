import SwiftUI
import SwiftData
import UniformTypeIdentifiers

private enum TaskFilter: String, CaseIterable {
    case today = "今天", inbox = "收件箱", upcoming = "即将到期", overdue = "已逾期", undated = "无日期", all = "全部", completed = "已完成"
}

struct TasksView: View {
    @Environment(\.modelContext) private var context
    @Environment(CalendarNavigation.self) private var nav
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \TodoItem.sortOrder) private var tasks: [TodoItem]
    @Query(sort: \TaskList.sortOrder) private var lists: [TaskList]
    @Query private var events: [CalendarEvent]
    @Query private var calendars: [CalendarFolder]
    @State private var filter: TaskFilter = .today
    @State private var selectedDate = Date()
    @State private var listID: UUID?
    @State private var showEditor = false
    @State private var editingTask: TodoItem?
    @State private var manageLists = false
    @State private var bulkMode = false
    @State private var selected: Set<UUID> = []
    @State private var error: String?
    @State private var pendingDelete: TodoItem?
    @State private var showBulkDelete = false
    @State private var undoMessage: String?
    @State private var undoAction: (() -> Void)?
    @State private var undoDismissTask: Task<Void, Never>?
    private var cal: Calendar { settings.calendar }
    private var visibleTasks: [TodoItem] {
        let now = Date()
        return tasks.filter { task in
            guard task.deletedAt == nil, task.parentID == nil else { return false }
            if let listID { return task.listID == listID && !task.isCompleted && task.status != "cancelled" }
            switch filter {
            case .all: return !task.isCompleted && task.status != "cancelled"
            case .today: return !task.isCompleted && task.status != "cancelled" && task.dueAt.map { cal.isDate($0, inSameDayAs: selectedDate) } == true
            case .inbox: return !task.isCompleted && task.status != "cancelled" && (task.listID == nil || lists.contains { $0.id == task.listID && $0.name == "收件箱" })
            case .upcoming: return !task.isCompleted && task.status != "cancelled" && task.dueAt.map { $0 >= cal.startOfDay(for: now) && $0 < cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: now))! } == true
            case .overdue: return !task.isCompleted && task.status != "cancelled" && task.dueAt.map { $0 < now } == true
            case .undated: return !task.isCompleted && task.status != "cancelled" && task.dueAt == nil
            case .completed: return task.isCompleted
            }
        }.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            return (lhs.dueAt ?? .distantFuture) < (rhs.dueAt ?? .distantFuture)
        }
    }
    private var agenda: [EventOccurrence] {
        let start = cal.startOfDay(for: selectedDate)
        let hidden = Set(calendars.filter { !$0.isVisible }.map(\.id))
        return CalendarEngine.occurrences(events: events.filter { event in event.calendarID.map { !hidden.contains($0) } ?? true }, from: start, to: cal.date(byAdding: .day, value: 1, to: start)!, calendar: cal)
    }
    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "待办") {
                HStack(spacing: 18) {
                    NavigationLink { FocusHubView().toolbar(.visible, for: .navigationBar) } label: { Image(systemName: "timer").font(.system(size: 20)).foregroundStyle(.primary) }.accessibilityLabel("专注、习惯与目标")
                    Menu {
                        Button("新建待办", systemImage: "plus") { editingTask = nil; showEditor = true }
                        Button("管理清单", systemImage: "list.bullet.rectangle") { manageLists = true }
                        Button(bulkMode ? "退出多选" : "批量操作", systemImage: "checkmark.circle") { bulkMode.toggle(); selected.removeAll() }
                    } label: { Image(systemName: "ellipsis").font(.system(size: 22)).foregroundStyle(.primary) }.accessibilityLabel("待办操作")
                }
            }
            ScrollView {
                VStack(spacing: 18) {
                    dateStrip
                    if let error { ErrorBanner(message: error) }
                    if filter == .today && listID == nil { agendaCard }
                    filterStrip
                    taskCard
                    if bulkMode && !selected.isEmpty { bulkActions }
                    NavigationLink { HabitsView().toolbar(.visible, for: .navigationBar) } label: {
                        HStack { Label("每天一点，成为更好的自己", systemImage: "leaf"); Spacer(); Image(systemName: "chevron.right") }.font(.system(size: 13)).foregroundStyle(Palette.muted).padding(15).appCard(padding: 0)
                    }
                }.padding(.horizontal, 20).padding(.bottom, 24)
            }
        }.pageBackground()
            .overlay(alignment: .bottom) {
                if let undoMessage {
                    HStack(spacing: 12) {
                        Text(undoMessage).font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 8)
                        if let undoAction {
                            Button("撤销") {
                                undoDismissTask?.cancel()
                                undoAction()
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    self.undoMessage = nil
                                    self.undoAction = nil
                                }
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(settings.accent)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    .padding(.horizontal, 24).padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showEditor) { TaskEditorView(task: editingTask, initialDate: cal.startOfDay(for: selectedDate), initialListID: listID) }
            .sheet(isPresented: $manageLists) { TaskListsView() }
            .alert("删除这个待办？", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
                Button("取消", role: .cancel) { pendingDelete = nil }
                Button("删除", role: .destructive) { if let item = pendingDelete { delete([item.id]) }; pendingDelete = nil }
            } message: { Text("子任务也会一并移到已删除状态。") }
            .alert("删除已选的待办？", isPresented: $showBulkDelete) { Button("取消", role: .cancel) {}; Button("删除", role: .destructive) { delete(selected); selected.removeAll() } }
    }
    private var dateStrip: some View {
        VStack(spacing: 18) {
            HStack {
                Text(settings.calendarText(selectedDate, format: "M月d日 EEEE")).font(.system(size: 18, weight: .semibold))
                Spacer()
                Button("今天") { selectedDate = Date(); filter = .today; listID = nil }.font(.system(size: 12)).padding(.horizontal, 10).padding(.vertical, 5).background(settings.accent.opacity(0.08), in: Capsule())
            }
            HStack(spacing: 0) {
                ForEach(CalendarEngine.weekDays(containing: selectedDate, calendar: cal), id: \.self) { day in
                    let active = cal.isDate(day, inSameDayAs: selectedDate)
                    Button { selectedDate = day; filter = .today; listID = nil } label: {
                        VStack(spacing: 5) { Text(settings.calendarText(day, format: "EEE")).font(.system(size: 11)); Text("\(cal.component(.day, from: day))").font(.system(size: 18, weight: .medium)) }.foregroundStyle(active ? .white : .primary).frame(maxWidth: .infinity).frame(height: 60).background(active ? settings.accent : .clear, in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(.plain)
                }
            }
        }
    }
    private var agendaCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if agenda.isEmpty { EmptyState(symbol: "sun.max", title: "这一天，留一点从容", message: "还没有安排日程") }
            ForEach(Array(agenda.enumerated()), id: \.element.id) { index, occurrence in
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 0) { Circle().fill(Color(hex: occurrence.event.colorHex).gradient).frame(width: 16, height: 16); Rectangle().fill(Palette.muted.opacity(0.18)).frame(width: 1).frame(maxHeight: .infinity) }.frame(width: 16)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(occurrence.event.isAllDay ? "全天" : "\(time(occurrence.start))—\(time(occurrence.end))").font(.system(size: 14))
                        Text(occurrence.event.title).font(.system(size: 16, weight: .semibold))
                        if !occurrence.event.location.isEmpty { Text(occurrence.event.location).font(.system(size: 13)).foregroundStyle(Palette.muted) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: occurrence.event.symbol).font(.system(size: 21)).foregroundStyle(Color(hex: occurrence.event.colorHex))
                }.frame(minHeight: 94, alignment: .top)
                    .padding(.top, index == 0 ? 4 : 0)
                    .contentShape(Rectangle())
                    .onTapGesture { nav.presentation = .detail(occurrence.event, occurrence.start) }
                    .accessibilityAddTraits(.isButton)
            }
        }.appCard(padding: 18)
    }
    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TaskFilter.allCases, id: \.self) { value in
                    Button(value.rawValue) { filter = value; listID = nil; selected.removeAll() }.font(.system(size: 12, weight: filter == value && listID == nil ? .semibold : .regular)).padding(.horizontal, 13).padding(.vertical, 8).background(filter == value && listID == nil ? settings.accent.opacity(0.12) : Color.clear, in: Capsule()).foregroundStyle(filter == value && listID == nil ? settings.accent : Palette.muted)
                }
                ForEach(lists.filter { !$0.isArchived }) { list in
                    Button(list.name) { listID = list.id; selected.removeAll() }.font(.system(size: 12)).padding(.horizontal, 13).padding(.vertical, 8).background(listID == list.id ? Color(hex: list.colorHex).opacity(0.14) : .clear, in: Capsule()).foregroundStyle(Color(hex: list.colorHex))
                }
            }
        }
    }
    private var taskCard: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("\(listID.flatMap { id in lists.first { $0.id == id }?.name } ?? "待办清单") · \(visibleTasks.count)").font(.system(size: 16, weight: .semibold)); Spacer()
                Button { editingTask = nil; showEditor = true } label: { Image(systemName: "plus.circle.fill").font(.system(size: 23)).foregroundStyle(settings.accent) }.accessibilityLabel("新建待办")
            }
            if visibleTasks.isEmpty { EmptyState(symbol: "checkmark.circle", title: filter == .completed ? "每一份努力，都值得记录" : "清单已清空，享受当下", message: filter == .completed ? "完成一个待办后，会显示在这里" : "轻点 +，添加一个新的小目标") }
            ForEach(visibleTasks) { item in
                taskRow(item)
                    .draggable(item.id.uuidString)
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first.flatMap(UUID.init(uuidString:)), let dragged = tasks.first(where: { $0.id == id }), dragged.id != item.id else { return false }
                        var reordered = visibleTasks.filter { $0.id != id }; let target = reordered.firstIndex { $0.id == item.id } ?? 0; reordered.insert(dragged, at: target)
                        for (index, task) in reordered.enumerated() { task.sortOrder = index; task.updatedAt = Date() }; persist(); return true
                    }
            }
        }.appCard()
    }
    private func taskRow(_ item: TodoItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                if bulkMode { if selected.contains(item.id) { selected.remove(item.id) } else { selected.insert(item.id) } }
                else {
                    do {
                        let wasCompleted = item.isCompleted
                        try DataStore.toggleTask(item, context: context)
                        Task { await NotificationService.shared.reschedule(context: context) }
                        showUndo(wasCompleted ? "已恢复待办「\(item.title)」" : "已完成「\(item.title)」") {
                            do { try DataStore.toggleTask(item, context: context); Task { await NotificationService.shared.reschedule(context: context) } } catch { self.error = error.localizedDescription }
                        }
                    } catch { self.error = error.localizedDescription }
                }
            } label: {
                Image(systemName: (bulkMode ? selected.contains(item.id) : item.isCompleted) ? "checkmark.circle.fill" : "circle").font(.system(size: 23, weight: .light)).foregroundStyle(item.isCompleted ? Palette.green : (bulkMode && selected.contains(item.id) ? settings.accent : Palette.muted))
            }.buttonStyle(.plain).accessibilityLabel(item.isCompleted ? "撤销完成" : "完成待办")
            Button { editingTask = item; showEditor = true } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title).font(.system(size: 16)).strikethrough(item.isCompleted).foregroundStyle(item.isCompleted ? Palette.muted : .primary)
                    HStack(spacing: 8) {
                        if let due = item.dueAt { Text(settings.calendarText(due, format: "M月d日") + " " + settings.timeText(due)).foregroundStyle(due < Date() && !item.isCompleted ? Palette.danger : Palette.muted) }
                        let children = tasks.filter { $0.parentID == item.id && $0.deletedAt == nil }
                        if !children.isEmpty { Label("\(children.filter(\.isCompleted).count)/\(children.count)", systemImage: "checklist") }
                        if item.status == "inProgress" { Text("进行中").foregroundStyle(settings.accent) }
                    }.font(.system(size: 10)).foregroundStyle(Palette.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            if item.priority > 1 { Image(systemName: "flag.fill").font(.system(size: 12)).foregroundStyle(item.priority == 3 ? Palette.danger : Palette.orange) }
        }.contextMenu {
            Button("编辑", systemImage: "pencil") { editingTask = item; showEditor = true }
            Button("安排到明天", systemImage: "calendar.badge.plus") { item.dueAt = cal.date(byAdding: .day, value: 1, to: Date()); item.updatedAt = Date(); persist(); Task { await NotificationService.shared.scheduleTask(item) } }
            Button("转换为日程", systemImage: "arrow.right.square") { convert(item) }
            Menu("移动到清单") {
                Button("收件箱") { item.listID = nil; persist() }
                ForEach(lists.filter { !$0.isArchived }) { list in Button(list.name) { item.listID = list.id; persist() } }
            }
            Button("删除", systemImage: "trash", role: .destructive) { pendingDelete = item }
        }
    }
    private var bulkActions: some View {
        HStack {
            Text("已选 \(selected.count) 项").font(.caption); Spacer()
            Button("完成") { for task in tasks where selected.contains(task.id) && !task.isCompleted { do { try DataStore.toggleTask(task, context: context) } catch { self.error = error.localizedDescription } }; selected.removeAll(); Task { await NotificationService.shared.reschedule(context: context) } }
            Menu("移动") { Button("收件箱") { bulkMove(nil) }; ForEach(lists.filter { !$0.isArchived }) { list in Button(list.name) { bulkMove(list.id) } } }
            Button("删除", role: .destructive) { showBulkDelete = true }
        }.font(.system(size: 13)).appCard()
    }
    private func bulkMove(_ id: UUID?) { for task in tasks where selected.contains(task.id) { task.listID = id; task.updatedAt = Date() }; persist(); selected.removeAll() }
    private func delete(_ ids: Set<UUID>) {
        let affected = tasks.filter { ids.contains($0.id) || $0.parentID.map(ids.contains) == true }
        for task in affected { task.deletedAt = Date(); task.updatedAt = Date() }
        persist()
        Task { await NotificationService.shared.reschedule(context: context) }
        if !affected.isEmpty {
            showUndo("已删除 \(ids.count) 项待办") {
                for task in affected { task.deletedAt = nil; task.updatedAt = Date() }
                persist()
                Task { await NotificationService.shared.reschedule(context: context) }
            }
        }
    }
    private func showUndo(_ message: String, action: @escaping () -> Void) {
        undoDismissTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            undoMessage = message
            undoAction = action
        }
        undoDismissTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                undoMessage = nil
                undoAction = nil
            }
        }
    }
    private func convert(_ task: TodoItem) {
        if events.contains(where: { $0.linkedTaskID == task.id && $0.deletedAt == nil }) { error = "这个待办已关联日程，可在日历中编辑。"; return }
        let start = task.dueAt ?? Date(); let event = CalendarEvent(title: task.title, startAt: start, endAt: start.addingTimeInterval(Double(max(5, task.estimatedMinutes)) * 60))
        event.notes = task.notes; event.attachmentPaths = task.attachmentPaths; event.linkedTaskID = task.id; event.reminderMinutes = task.reminderMinutes < 0 ? [] : [task.reminderMinutes]; context.insert(event); persist(); Task { await NotificationService.shared.reschedule(context: context) }
    }
    private func persist() { do { try DataStore.save(context: context); error = nil } catch { self.error = "保存失败：\(error.localizedDescription)" } }
    private func time(_ date: Date) -> String { let f = DateFormatter(); f.dateFormat = settings.use24Hour ? "HH:mm" : "a h:mm"; f.locale = Locale(identifier: "zh_CN"); f.timeZone = cal.timeZone; return f.string(from: date) }
}

private struct SubtaskDraft: Identifiable { var id = UUID(); var title = ""; var completed = false; var existingID: UUID? }

struct TaskEditorView: View {
    var task: TodoItem? = nil
    var initialDate: Date? = nil
    var initialTitle: String = ""
    var initialPriority: Int = 1
    var initialRecurrence: String = "none"
    var initialReminder: Int = 15
    var initialListID: UUID? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query private var tasks: [TodoItem]
    @Query private var lists: [TaskList]
    @Query private var goals: [Goal]
    @State private var loaded = false
    @State private var title = ""
    @State private var notes = ""
    @State private var hasDue = true
    @State private var dueAt = Date().addingTimeInterval(3600)
    @State private var priority = 1
    @State private var status = "pending"
    @State private var listID: UUID?
    @State private var goalID: UUID?
    @State private var tags = ""
    @State private var estimate = 25
    @State private var actual = 0
    @State private var reminder = 15
    @State private var recurrence = "none"
    @State private var subtasks: [SubtaskDraft] = []
    @State private var attachments: [String] = []
    @State private var importedAttachments: [String] = []
    @State private var originalAttachments: [String] = []
    @State private var committed = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("想完成什么？", text: $title).font(.title3.weight(.medium)); TextField("备注、链接或详细描述", text: $notes, axis: .vertical).lineLimit(3...7) }
                Section("计划") {
                    Toggle("截止日期", isOn: $hasDue)
                    if hasDue {
                        DatePicker("截止时间", selection: $dueAt).environment(\.timeZone, settings.calendar.timeZone)
                        Picker("提醒", selection: $reminder) {
                            Text("不提醒").tag(-1); Text("准时").tag(0); Text("提前 5 分钟").tag(5); Text("提前 15 分钟").tag(15); Text("提前 1 小时").tag(60); Text("提前 1 天").tag(1440); Text("自定义提前 45 分钟").tag(45)
                            if ![-1,0,5,15,45,60,1440].contains(reminder) { Text("提前 \(reminder) 分钟").tag(reminder) }
                        }
                        if reminder >= 0 { HStack { Text("提前分钟数"); Spacer(); TextField("15", value: $reminder, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 100) } }
                    }
                    Picker("优先级", selection: $priority) { Text("低").tag(0); Text("中").tag(1); Text("高").tag(2); Text("紧急").tag(3) }
                    Picker("状态", selection: $status) { Text("未开始").tag("pending"); Text("进行中").tag("inProgress"); Text("已完成").tag("completed"); Text("已取消").tag("cancelled") }
                    Picker("重复", selection: $recurrence) { Text("不重复").tag("none"); Text("每天").tag("daily"); Text("工作日").tag("workdays"); Text("每周").tag("weekly"); Text("每月").tag("monthly"); Text("每年").tag("yearly") }
                    if recurrence != "none" { Text("完成后会在下一个周期创建新的待办。").font(.caption).foregroundStyle(.secondary) }
                }
                Section("归属与时间") {
                    Picker("清单", selection: $listID) { Text("收件箱").tag(nil as UUID?); ForEach(lists.filter { !$0.isArchived || $0.id == listID }) { Text($0.name).tag(Optional($0.id)) } }
                    Picker("关联目标 / 项目", selection: $goalID) { Text("无").tag(nil as UUID?); ForEach(goals.filter { $0.status == "active" || $0.id == goalID }) { Text($0.title).tag(Optional($0.id)) } }
                    TextField("标签，用逗号分隔", text: $tags)
                    Stepper("预计耗时 \(estimate) 分钟", value: $estimate, in: 5...1440, step: 5)
                    Stepper("实际耗时 \(actual) 分钟", value: $actual, in: 0...100_000, step: 5)
                }
                Section("子任务") {
                    ForEach($subtasks) { $subtask in HStack { Button { subtask.completed.toggle() } label: { Image(systemName: subtask.completed ? "checkmark.circle.fill" : "circle") }.buttonStyle(.plain); TextField("子任务", text: $subtask.title) } }.onDelete { subtasks.remove(atOffsets: $0) }.onMove { subtasks.move(fromOffsets: $0, toOffset: $1) }
                    Button("添加子任务", systemImage: "plus") { subtasks.append(SubtaskDraft()) }; if !subtasks.isEmpty { EditButton() }
                }
                Section("附件") { AttachmentEditor(paths: $attachments, importedPaths: $importedAttachments) }
                if let error { Section { ErrorBanner(message: error) } }
            }.scrollContentBackground(.hidden).pageBackground().navigationTitle(task == nil ? "新建待办" : "待办详情").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("保存", action: save).fontWeight(.semibold) } }
        }.onAppear(perform: load).onDisappear { if !committed { AttachmentStore.remove(importedAttachments) } }
    }
    private func load() {
        guard !loaded else { return }; loaded = true
        guard let task else {
            title = initialTitle; priority = initialPriority; recurrence = initialRecurrence; reminder = initialReminder; listID = initialListID
            if let initialDate { let midnight = settings.calendar.component(.hour, from: initialDate) == 0 && settings.calendar.component(.minute, from: initialDate) == 0; dueAt = midnight ? settings.calendar.date(bySettingHour: 18, minute: 0, second: 0, of: initialDate) ?? initialDate : initialDate }; return
        }; title = task.title; notes = task.notes; hasDue = task.dueAt != nil; dueAt = task.dueAt ?? Date(); priority = task.priority; status = task.status; listID = task.listID; goalID = task.goalID; tags = task.tags; estimate = task.estimatedMinutes; actual = task.actualMinutes; reminder = task.reminderMinutes; recurrence = task.recurrence; attachments = task.attachmentPaths; originalAttachments = task.attachmentPaths
        subtasks = tasks.filter { $0.parentID == task.id && $0.deletedAt == nil }.sorted { $0.sortOrder < $1.sortOrder }.map { SubtaskDraft(title: $0.title, completed: $0.isCompleted, existingID: $0.id) }
    }
    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { error = "请填写待办标题"; return }
        guard recurrence == "none" || hasDue else { error = "重复待办需要设置截止日期"; return }
        guard (-1...525600).contains(reminder) else { error = "提醒分钟数需在 0 到 525600 之间，或选择不提醒"; return }
        let item = task ?? TodoItem(title: trimmed); if task == nil { context.insert(item) }
        let completing = status == "completed" && !item.isCompleted
        item.title = trimmed; item.notes = notes; item.attachmentPaths = attachments; item.dueAt = hasDue ? dueAt : nil; item.priority = priority; item.listID = listID; item.goalID = goalID; item.tags = tags; item.estimatedMinutes = estimate; item.actualMinutes = actual; item.reminderMinutes = reminder; item.recurrence = recurrence; item.updatedAt = Date()
        let retained = Set(subtasks.compactMap(\.existingID))
        for child in tasks where child.parentID == item.id && !retained.contains(child.id) { child.deletedAt = Date() }
        for (index, draft) in subtasks.enumerated() where !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let child = draft.existingID.flatMap { id in tasks.first { $0.id == id } } ?? TodoItem(title: draft.title)
            if draft.existingID == nil { context.insert(child) }; child.parentID = item.id; child.title = draft.title; child.status = draft.completed ? "completed" : "pending"; child.completedAt = draft.completed ? (child.completedAt ?? Date()) : nil; child.sortOrder = index; child.listID = listID; child.updatedAt = Date()
        }
        do {
            if completing { try DataStore.toggleTask(item, context: context) } else { item.status = status; item.completedAt = status == "completed" ? item.completedAt ?? Date() : nil; try context.save() }
            committed = true; AttachmentStore.removeIfUnreferenced(originalAttachments + importedAttachments, context: context); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context, requestPermissionIfNeeded: hasDue && reminder >= 0) }; dismiss()
        } catch { context.rollback(); self.error = "保存失败：\(error.localizedDescription)" }
    }
}

private struct TaskListsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \TaskList.sortOrder) private var lists: [TaskList]
    @Query private var tasks: [TodoItem]
    @State private var name = ""
    @State private var color = "3978FF"
    @State private var error: String?
    @State private var renaming: TaskList?
    @State private var renameText = ""
    @State private var deleting: TaskList?
    var body: some View {
        NavigationStack {
            List {
                Section("我的清单 · 长按拖动排序") {
                    ForEach(lists) { list in
                        HStack { Circle().fill(Color(hex: list.colorHex)).frame(width: 10, height: 10); Text(list.name); Spacer(); if list.isArchived { Text("已归档").font(.caption).foregroundStyle(.secondary) }; Text("\(tasks.filter { $0.listID == list.id && !$0.isCompleted && $0.deletedAt == nil }.count)").foregroundStyle(.secondary) }
                            .swipeActions { Button(list.isArchived ? "恢复" : "归档") { list.isArchived.toggle(); persist() }.tint(.orange); Button("删除", role: .destructive) { deleting = list } }
                            .contextMenu {
                                Button("重命名", systemImage: "pencil") { renameText = list.name; renaming = list }
                                Menu("清单颜色") { ForEach(Palette.colors, id: \.self) { hex in Button { list.colorHex = hex; persist() } label: { Label(hex, systemImage: list.colorHex == hex ? "checkmark.circle.fill" : "circle.fill") } } }
                            }
                    }.onMove { offsets, destination in var ordered = lists; ordered.move(fromOffsets: offsets, toOffset: destination); for (index, list) in ordered.enumerated() { list.sortOrder = index }; persist() }
                }
                Section("新建清单") { TextField("清单名称", text: $name); ColorPickerRow(hex: $color); Button("创建清单") { let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines); guard !trimmed.isEmpty else { return }; let item = TaskList(name: trimmed, colorHex: color); item.sortOrder = lists.count; context.insert(item); persist(); name = "" } }
                if let error { ErrorBanner(message: error) }
            }.navigationTitle("清单管理").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } }; ToolbarItem(placement: .primaryAction) { EditButton() } }
        }.alert("重命名清单", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) { TextField("清单名称", text: $renameText); Button("取消", role: .cancel) { renaming = nil }; Button("保存") { let title = renameText.trimmingCharacters(in: .whitespacesAndNewlines); if !title.isEmpty { renaming?.name = title; persist() }; renaming = nil } }
            .alert("删除这个清单？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) { Button("取消", role: .cancel) { deleting = nil }; Button("删除", role: .destructive) { if let deleting { for task in tasks where task.listID == deleting.id { task.listID = nil; task.updatedAt = Date() }; context.delete(deleting); persist() }; deleting = nil } } message: { Text("其中的待办会移到收件箱。") }
    }
    private func persist() { do { try DataStore.save(context: context) } catch { self.error = error.localizedDescription } }
}
