import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct EventDraft {
    var title = ""
    var notes = ""
    var start = Date()
    var end = Date().addingTimeInterval(3600)
    var allDay = false
    var calendarID: UUID?
    var color = "3978FF"
    var symbol = "calendar"
    var location = ""
    var category = "生活"
    var recurrence = "none"
    var interval = 1
    var weekdays: [Int] = []
    var ordinal = 0
    var ending = "never"
    var repeatEnd = Date().addingTimeInterval(86400 * 90)
    var repeatCount = 10
    var reminders = [15]
    var participants = ""
    var tags = ""
    var attachments: [String] = []
    var linkedTaskID: UUID?
    var linkedHabitID: UUID?
    var availability = "忙碌"
    var privacy = "私密"
    var timeZoneID = TimeZone.current.identifier
    init(event: CalendarEvent? = nil, date: Date, calendar: Calendar = .current) {
        var cal = calendar
        cal.timeZone = TimeZone(identifier: event?.timeZoneID ?? calendar.timeZone.identifier) ?? calendar.timeZone
        timeZoneID = cal.timeZone.identifier
        let isMidnight = cal.component(.hour, from: date) == 0 && cal.component(.minute, from: date) == 0
        start = event?.startAt ?? (isMidnight ? cal.date(bySettingHour: 14, minute: 0, second: 0, of: date) ?? date : date)
        end = event?.endAt ?? start.addingTimeInterval(3600)
        guard let event else { return }
        title = event.title; notes = event.notes; allDay = event.isAllDay; calendarID = event.calendarID
        if allDay { end = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: event.endAt)) ?? event.startAt }
        color = event.colorHex; symbol = event.symbol; location = event.location; category = event.category
        recurrence = event.recurrence; interval = event.recurrenceInterval; weekdays = event.recurrenceWeekdays; ordinal = event.recurrenceMonthOrdinal
        if let endDate = event.recurrenceEnd { ending = "date"; repeatEnd = endDate }
        else if event.recurrenceCount > 0 { ending = "count"; repeatCount = event.recurrenceCount }
        reminders = event.reminderMinutes; participants = event.participants; tags = event.tags
        attachments = event.attachmentPaths; linkedTaskID = event.linkedTaskID; linkedHabitID = event.linkedHabitID; availability = event.availability; privacy = event.privacy; timeZoneID = event.timeZoneID
    }
    func apply(to event: CalendarEvent, calendar: Calendar) {
        var zoneCalendar = calendar
        zoneCalendar.timeZone = TimeZone(identifier: timeZoneID) ?? calendar.timeZone
        event.title = title.trimmed; event.notes = notes; event.startAt = start; event.endAt = end
        event.isAllDay = allDay; event.calendarID = calendarID; event.colorHex = color; event.symbol = symbol
        event.location = location; event.category = category; event.recurrence = recurrence
        event.recurrenceInterval = interval; event.recurrenceWeekdays = weekdays; event.recurrenceMonthOrdinal = ordinal
        event.recurrenceEnd = recurrence != "none" && ending == "date" ? inclusiveRepeatEnd(calendar: zoneCalendar) : nil
        event.recurrenceCount = recurrence != "none" && ending == "count" ? repeatCount : 0
        event.reminderMinutes = reminders.sorted(); event.participants = participants; event.tags = tags
        event.attachmentPaths = attachments; event.availability = availability; event.privacy = privacy
        event.linkedTaskID = linkedTaskID; event.linkedHabitID = linkedHabitID
        event.timeZoneID = timeZoneID; event.updatedAt = .now
        if allDay { event.startAt = zoneCalendar.startOfDay(for: start); event.endAt = zoneCalendar.date(byAdding: .day, value: 1, to: zoneCalendar.startOfDay(for: end)) ?? end }
    }
    func inclusiveRepeatEnd(calendar: Calendar) -> Date {
        var zoneCalendar = calendar
        zoneCalendar.timeZone = TimeZone(identifier: timeZoneID) ?? calendar.timeZone
        let nextDay = zoneCalendar.date(byAdding: .day, value: 1, to: zoneCalendar.startOfDay(for: repeatEnd)) ?? repeatEnd
        return nextDay.addingTimeInterval(-1)
    }
}

struct EventComposerView: View {
    let event: CalendarEvent?
    let startDate: Date
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \CalendarFolder.createdAt) private var calendars: [CalendarFolder]
    @Query private var events: [CalendarEvent]
    @Query private var habits: [Habit]
    @State private var draft: EventDraft
    @State private var showMore = false
    @State private var showFilePicker = false
    @State private var showVoice = false
    @State private var voiceApplyPending = false
    @State private var showLocationPicker = false
    @State private var error: String?
    @State private var conflictNames: [String] = []
    @State private var confirmConflict = false
    @State private var editingSingle = false
    @State private var customReminder = 45
    @State private var naturalInput = ""
    @State private var parsedWarnings: [String] = []
    @State private var parsedTask: ParsedEvent?
    @State private var confirmParsedTask = false
    @State private var showParsedTask = false
    @State private var importedPaths: [String] = []
    @State private var originalPaths: [String] = []
    @State private var hasSaved = false
    @FocusState private var titleFocused: Bool

    init(event: CalendarEvent? = nil, startDate: Date = Date(), rangeEnd: Date? = nil, linkedHabit: Habit? = nil) {
        self.event = event; self.startDate = startDate
        var value = EventDraft(event: event, date: startDate, calendar: AppSettings.shared.calendar)
        if event == nil, let rangeEnd { value.start = startDate; value.end = rangeEnd; value.allDay = true }
        if event == nil, let linkedHabit { value.title = linkedHabit.title; value.symbol = linkedHabit.symbol; value.color = linkedHabit.colorHex; value.linkedHabitID = linkedHabit.id; value.category = linkedHabit.symbol.contains("figure") ? "运动" : "生活" }
        _draft = State(initialValue: value)
        _originalPaths = State(initialValue: event?.attachmentPaths ?? [])
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SheetHeader(title: event == nil ? "新建日程" : "编辑日程", cancel: { dismiss() }, save: { validate() })
                ScrollView {
                    VStack(spacing: 16) {
                        Image(systemName: "calendar").font(.system(size: 34, weight: .medium)).foregroundStyle(settings.accent).frame(width: 76, height: 76).background(Palette.purple.opacity(0.1), in: Circle()).padding(.top, 2)
                        TextField("请输入事件标题…", text: $draft.title).font(.system(size: 17)).padding(16).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 16)).focused($titleFocused).accessibilityLabel("事件标题")
                        if let error { ErrorBanner(message: error) }
                        ForEach(parsedWarnings, id: \.self) { warning in ErrorBanner(message: warning) }
                        if event?.recurrence != "none", event != nil {
                            Picker("编辑范围", selection: $editingSingle) { Text("整个重复系列").tag(false); Text("仅这一次").tag(true) }.pickerStyle(.segmented)
                                .onChange(of: editingSingle) { _, single in
                                    if single, let event {
                                        var calendar = settings.calendar; calendar.timeZone = TimeZone(identifier: event.timeZoneID) ?? calendar.timeZone
                                        draft.start = startDate; let exclusiveEnd = CalendarEngine.occurrenceEnd(event: event, start: startDate, calendar: calendar); draft.end = event.isAllDay ? calendar.date(byAdding: .day, value: -1, to: exclusiveEnd) ?? startDate : exclusiveEnd; draft.recurrence = "none"
                                    }
                                    else if let event { draft = EventDraft(event: event, date: startDate, calendar: settings.calendar) }
                                }
                        }
                        mainFields
                        Button { withAnimation(.easeInOut(duration: 0.2)) { showMore.toggle() } } label: { HStack(spacing: 5) { Text(showMore ? "收起设置" : "更多设置"); Image(systemName: showMore ? "chevron.up" : "chevron.down").font(.system(size: 10)) }.font(.system(size: 14)).foregroundStyle(Palette.muted).padding(10) }
                        if showMore { extraFields }
                        if event == nil { quickTemplates }
                        PrimaryButton(title: "保存", action: { validate() }).padding(.top, 10).padding(.bottom, 18)
                    }.padding(.horizontal, 20)
                }.scrollIndicators(.hidden)
            }.pageBackground()
                .toolbar(.hidden, for: .navigationBar)
                .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.image, .pdf, .plainText, .data], allowsMultipleSelection: true, onCompletion: importAttachments)
                .confirmationDialog("与已有日程时间重叠", isPresented: $confirmConflict, titleVisibility: .visible) { Button("仍然保存") { save() }; Button("返回调整", role: .cancel) { } } message: { Text(conflictNames.joined(separator: "、")) }
                .confirmationDialog("这句话识别为待办", isPresented: $confirmParsedTask, titleVisibility: .visible) {
                    Button("检查并创建待办") { showParsedTask = true }
                    Button("作为日程继续编辑") { if let parsedTask { applyParsed(parsedTask) } }
                    Button("取消", role: .cancel) {}
                } message: { Text(parsedTask.map { "\($0.title) · \($0.startAt.formatted(date: .abbreviated, time: .shortened))" } ?? "请确认类型与日期") }
                .sheet(isPresented: $showParsedTask) { if let parsedTask { TaskEditorView(initialDate: parsedTask.startAt, initialTitle: parsedTask.title, initialPriority: parsedTask.priority, initialRecurrence: parsedTask.recurrence, initialReminder: parsedTask.reminderMinutes.first ?? -1) } }
                .sheet(isPresented: $showVoice, onDismiss: { if voiceApplyPending { voiceApplyPending = false; parseNaturalLanguage() } }) { VoiceInputView { naturalInput = $0; voiceApplyPending = true } }
                .sheet(isPresented: $showLocationPicker) { LocationPickerView(selection: $draft.location) { minutes in guard minutes > 0 else { return }; let reminder = minutes + 15; if !draft.reminders.contains(reminder) && draft.reminders.count < 5 { draft.reminders.append(reminder) } } }
                .onChange(of: draft.allDay) { _, allDay in
                    if allDay { var calendar = settings.calendar; calendar.timeZone = TimeZone(identifier: draft.timeZoneID) ?? calendar.timeZone; draft.start = calendar.startOfDay(for: draft.start); draft.end = max(draft.start, calendar.startOfDay(for: draft.end)) }
                    else if draft.end <= draft.start { draft.end = draft.start.addingTimeInterval(3600) }
                }
                .onChange(of: draft.start) { old, new in
                    if draft.end < new || (!draft.allDay && draft.end == new) { draft.end = draft.allDay ? new : new.addingTimeInterval(max(60, draft.end.timeIntervalSince(old))) }
                    if draft.repeatEnd < new { draft.repeatEnd = new }
                }
                .onAppear { if event == nil && draft.calendarID == nil, let folder = calendars.first(where: \.isDefault) ?? calendars.first { draft.calendarID = folder.id; applyCalendarDefaults(folder) } }
                .onDisappear { if !hasSaved { AttachmentStore.remove(importedPaths) } }
        }.presentationDragIndicator(.visible)
    }

    private var mainFields: some View {
        VStack(spacing: 0) {
            field("开始时间", icon: "clock") { DatePicker("开始时间", selection: $draft.start, displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute]).labelsHidden().font(.footnote).environment(\.timeZone, TimeZone(identifier: draft.timeZoneID) ?? .current) }
            field("结束时间", icon: "clock") { DatePicker("结束时间", selection: $draft.end, in: draft.start..., displayedComponents: draft.allDay ? [.date] : [.date, .hourAndMinute]).labelsHidden().font(.footnote).environment(\.timeZone, TimeZone(identifier: draft.timeZoneID) ?? .current) }
            field("重复", icon: "repeat") { Picker("重复", selection: $draft.recurrence) { ForEach(Self.repeatOptions, id: \.0) { key, label in Text(label).tag(key) } }.labelsHidden().tint(Palette.muted).disabled(editingSingle) }
            if draft.recurrence != "none" { repeatFields }
            field("地点", icon: "mappin.and.ellipse") {
                HStack(spacing: 7) { TextField("请输入地点", text: $draft.location).multilineTextAlignment(.trailing).font(.system(size: 13)).textContentType(.fullStreetAddress); Button { showLocationPicker = true } label: { Image(systemName: "map").font(.system(size: 16)).foregroundStyle(settings.accent) }.accessibilityLabel("搜索地图地点与出行时间") }
            }
            field("提醒", icon: "bell") { Menu { ForEach([0,5,10,15,30,60,1440], id: \.self) { value in Button { toggleReminder(value) } label: { if draft.reminders.contains(value) { Label(reminderLabel(value), systemImage: "checkmark") } else { Text(reminderLabel(value)) } } }; Divider(); Button("不提醒") { draft.reminders = [] } } label: { HStack(spacing: 3) { Text(draft.reminders.isEmpty ? "不提醒" : draft.reminders.sorted().map(reminderLabel).joined(separator: "、")).lineLimit(1); Image(systemName: "chevron.right").font(.system(size: 10)) }.font(.system(size: 13)).foregroundStyle(Palette.muted) } }
            field("颜色", icon: "paintpalette") { ColorPickerRow(hex: $draft.color).scaleEffect(0.87, anchor: .trailing).frame(height: 30) }
        }
    }

    private var repeatFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            Stepper("每隔 \(draft.interval) \(repeatUnit)", value: $draft.interval, in: 1...99).font(.system(size: 13))
            if draft.recurrence == "weekly" {
                HStack(spacing: 5) { ForEach(1...7, id: \.self) { day in Button { if draft.weekdays.contains(day) { draft.weekdays.removeAll { $0 == day } } else { draft.weekdays.append(day) } } label: { Text(["日","一","二","三","四","五","六"][day-1]).font(.system(size: 11)).frame(maxWidth: .infinity).frame(height: 30).background(draft.weekdays.contains(day) ? settings.accent.opacity(0.16) : Color.primary.opacity(0.03), in: Circle()) }.buttonStyle(.plain) } }
            }
            if draft.recurrence == "monthly" {
                Picker("按月规则", selection: $draft.ordinal) { Text("每月同一天").tag(0); ForEach(1...4, id: \.self) { Text("每月第 \($0) 个星期").tag($0) }; Text("每月最后一个星期").tag(-1) }.font(.footnote)
                if draft.ordinal != 0 { Picker("星期", selection: Binding(get: { draft.weekdays.first ?? settings.calendar.component(.weekday, from: draft.start) }, set: { draft.weekdays = [$0] })) { ForEach(1...7, id: \.self) { Text(["星期日","星期一","星期二","星期三","星期四","星期五","星期六"][$0-1]).tag($0) } } }
            }
            Picker("结束重复", selection: $draft.ending) { Text("永不").tag("never"); Text("指定日期").tag("date"); Text("重复次数").tag("count") }.font(.footnote)
            if draft.ending == "date" { DatePicker("重复至", selection: $draft.repeatEnd, in: draft.start..., displayedComponents: .date).font(.footnote).environment(\.timeZone, TimeZone(identifier: draft.timeZoneID) ?? .current) }
            if draft.ending == "count" { Stepper("重复 \(draft.repeatCount) 次", value: $draft.repeatCount, in: 1...999).font(.footnote) }
        }.padding(14).background(settings.accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 12)).padding(.bottom, 8)
    }

    private var extraFields: some View {
        VStack(spacing: 0) {
            Toggle("全天日程", isOn: $draft.allDay).font(.system(size: 14)).padding(.vertical, 14)
            field("日历", icon: "calendar") { Picker("日历", selection: Binding(get: { draft.calendarID }, set: { value in draft.calendarID = value; if let folder = calendars.first(where: { $0.id == value }) { applyCalendarDefaults(folder) } })) { Text("未分类").tag(Optional<UUID>.none); ForEach(calendars) { Text($0.name).tag(Optional($0.id)) } }.labelsHidden().tint(Palette.muted) }
            field("分类", icon: "square.grid.2x2") { Picker("分类", selection: $draft.category) { ForEach(["生活","工作","会议","学习","运动","旅行","重要"], id: \.self) { Text($0).tag($0) } }.labelsHidden().tint(Palette.muted) }
            field("关联习惯", icon: "leaf") { Picker("关联习惯", selection: $draft.linkedHabitID) { Text("无").tag(nil as UUID?); ForEach(habits.filter { !$0.isArchived || $0.id == draft.linkedHabitID }) { Text($0.title).tag(Optional($0.id)) } }.labelsHidden().tint(Palette.muted) }
            field("图标", icon: "sparkles") { Picker("图标", selection: $draft.symbol) { ForEach(["calendar","video","dumbbell","fork.knife","book","airplane","heart","cross.case"], id: \.self) { Image(systemName: $0).tag($0) } }.labelsHidden().tint(Palette.muted) }
            field("时区", icon: "globe") { Picker("时区", selection: $draft.timeZoneID) { ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) } }.labelsHidden().tint(Palette.muted) }
            field("参与人", icon: "person.2") { TextField("姓名或邮箱，逗号分隔", text: $draft.participants).font(.system(size: 12)).multilineTextAlignment(.trailing).textInputAutocapitalization(.never) }
            field("标签", icon: "tag") { TextField("多个标签用逗号分隔", text: $draft.tags).font(.system(size: 12)).multilineTextAlignment(.trailing) }
            field("忙闲", icon: "circle.lefthalf.filled") { Picker("忙闲状态", selection: $draft.availability) { ForEach(["忙碌","空闲","暂定","外出"], id: \.self) { Text($0).tag($0) } }.labelsHidden() }
            field("隐私", icon: "lock") { Picker("隐私", selection: $draft.privacy) { ForEach(["私密","默认","仅显示忙闲"], id: \.self) { Text($0).tag($0) } }.labelsHidden() }
            HStack { Text("自定义提前提醒（分钟）").font(.system(size: 12)); Spacer(); TextField("45", value: $customReminder, format: .number).keyboardType(.numberPad).frame(width: 48).textFieldStyle(.roundedBorder); Button("添加") { if customReminder >= 0 && customReminder <= 525600 { toggleReminder(customReminder) } } }.padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 8) { Label("备注", systemImage: "text.alignleft").font(.system(size: 14)); TextField("会议链接、备忘或更多信息…", text: $draft.notes, axis: .vertical).lineLimit(3...7).font(.system(size: 13)) }.padding(.vertical, 14)
            VStack(alignment: .leading, spacing: 10) {
                HStack { Label("附件", systemImage: "paperclip").font(.system(size: 14)); Spacer(); Button("添加文件") { showFilePicker = true }.font(.system(size: 12)) }
                ForEach(draft.attachments, id: \.self) { path in HStack { Text(URL(fileURLWithPath: path).lastPathComponent).font(.system(size: 12)).lineLimit(1); Spacer(); Button { draft.attachments.removeAll { $0 == path } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.muted) }.accessibilityLabel("移除附件") } }
            }.padding(.vertical, 14)
        }
    }

    private var quickTemplates: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("快速开始").font(.system(size: 12)).foregroundStyle(Palette.muted)
            HStack(spacing: 7) { ForEach([("会议","video","3978FF"),("课程","book","A58BFF"),("运动","dumbbell","55CBB3"),("就医","cross.case","FF9DB7")], id: \.0) { label, symbol, color in Button { draft.title = label; draft.symbol = symbol; draft.color = color; draft.category = ["会议": "会议", "课程": "学习", "运动": "运动", "就医": "重要"][label] ?? "生活" } label: { Label(label, systemImage: symbol).font(.system(size: 11)).padding(.vertical, 9).frame(maxWidth: .infinity).foregroundStyle(Color(hex: color)).background(Color(hex: color).opacity(0.08), in: RoundedRectangle(cornerRadius: 10)) }.buttonStyle(.plain) } }
            HStack { TextField("试试：明天下午三点开会", text: $naturalInput).font(.system(size: 12)); Button { showVoice = true } label: { Image(systemName: "mic").font(.system(size: 16)) }.accessibilityLabel("语音输入"); Button("解析") { parseNaturalLanguage() }.font(.system(size: 12, weight: .medium)).disabled(naturalInput.trimmed.isEmpty) }.padding(12).background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
            Text("解析仅在本机运行，填入表单后可修改，点击保存才会创建。").font(.system(size: 10)).foregroundStyle(Palette.muted)
        }
    }

    private func field<Content: View>(_ label: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { HStack(spacing: 12) { Image(systemName: icon).font(.system(size: 16)).frame(width: 22); Text(label).font(.system(size: 14)).fixedSize(); Spacer(minLength: 8); content() }.frame(minHeight: 59); Rectangle().fill(Color.primary.opacity(0.045)).frame(height: 0.5) }
    }
    private var repeatUnit: String { ["daily":"天", "workdays":"个工作日", "weekly":"周", "monthly":"月", "yearly":"年"][draft.recurrence] ?? "天" }
    static let repeatOptions = [("none","不重复"),("daily","每天"),("workdays","每个工作日"),("weekly","每周 / 指定星期"),("monthly","每月"),("yearly","每年")]
    private func reminderLabel(_ minutes: Int) -> String { minutes == 0 ? "准时" : (minutes >= 1440 && minutes % 1440 == 0 ? "提前 \(minutes / 1440) 天" : minutes >= 60 && minutes % 60 == 0 ? "提前 \(minutes / 60) 小时" : "提前 \(minutes) 分钟") }
    private func applyCalendarDefaults(_ folder: CalendarFolder) {
        draft.color = folder.colorHex
        draft.reminders = folder.defaultReminder >= 0 ? [folder.defaultReminder] : []
        draft.privacy = ["private": "私密", "default": "默认", "busy": "仅显示忙闲"][folder.privacy] ?? "私密"
    }
    private func toggleReminder(_ value: Int) { if draft.reminders.contains(value) { draft.reminders.removeAll { $0 == value } } else if draft.reminders.count < 5 { draft.reminders.append(value) } else { error = "每个日程最多设置 5 个提醒。" } }
    private func parseNaturalLanguage() {
        let parsed = NaturalLanguageParser.parse(naturalInput, calendar: settings.calendar)
        if parsed.isTask { parsedTask = parsed; confirmParsedTask = true } else { applyParsed(parsed) }
    }
    private func applyParsed(_ parsed: ParsedEvent) {
        draft.title = parsed.title; draft.start = parsed.startAt; draft.allDay = parsed.isAllDay
        draft.end = parsed.isAllDay ? settings.calendar.date(byAdding: .day, value: -1, to: parsed.endAt) ?? parsed.startAt : parsed.endAt
        draft.recurrence = parsed.recurrence; draft.weekdays = parsed.recurrenceWeekdays; draft.reminders = parsed.reminderMinutes; parsedWarnings = parsed.warnings
    }

    private func validate() {
        error = nil
        guard !draft.title.trimmed.isEmpty else { error = "请填写事件标题。"; titleFocused = true; return }
        guard (draft.allDay ? draft.end >= draft.start : draft.end > draft.start) else { error = "结束时间须晚于开始时间。"; return }
        guard draft.recurrence == "none" || draft.ending != "date" || draft.inclusiveRepeatEnd(calendar: settings.calendar) >= draft.start else { error = "重复结束日期不能早于开始日期。"; return }
        guard draft.attachments.count <= 10 else { error = "每个事件最多添加 10 个附件。"; return }
        let candidate = CalendarEvent(title: draft.title, startAt: draft.start, endAt: draft.end)
        draft.apply(to: candidate, calendar: settings.calendar)
        let conflicts = CalendarEngine.conflicts(for: candidate, events: events.filter { $0.id != event?.id && $0.availability != "空闲" }, calendar: settings.calendar)
        conflictNames = Array(Set(conflicts.map(\.event.title))).sorted()
        if !conflictNames.isEmpty && draft.availability != "空闲" { confirmConflict = true } else { save() }
    }
    private func save() {
        do {
            let target: CalendarEvent
            if let event, editingSingle && event.recurrence != "none" {
                event.excludedDates.append(startDate); event.updatedAt = .now
                target = CalendarEvent(title: draft.title, startAt: draft.start, endAt: draft.end)
                target.seriesID = event.id; context.insert(target)
            } else if let event { target = event }
            else { target = CalendarEvent(title: draft.title, startAt: draft.start, endAt: draft.end); context.insert(target) }
            draft.apply(to: target, calendar: settings.calendar)
            try DataStore.save(context: context)
            AttachmentStore.removeIfUnreferenced(originalPaths + importedPaths, context: context)
            WidgetBridge.update(context: context)
            Task { await NotificationService.shared.reschedule(context: context, requestPermissionIfNeeded: !draft.reminders.isEmpty) }
            hasSaved = true
            dismiss()
        } catch { context.rollback(); self.error = "保存失败：\(error.localizedDescription)" }
    }
    private func importAttachments(_ result: Result<[URL], Error>) {
        do {
            let added = try AttachmentStore.importFiles(result.get(), existingCount: draft.attachments.count)
            draft.attachments.append(contentsOf: added); importedPaths.append(contentsOf: added)
        } catch { self.error = error.localizedDescription }
    }
}
