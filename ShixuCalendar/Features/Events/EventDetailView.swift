import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import UIKit

struct EventDetailView: View {
    let event: CalendarEvent
    let occurrenceStart: Date?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Environment(CalendarNavigation.self) private var nav
    @Query private var allEvents: [CalendarEvent]
    @Query private var habits: [Habit]
    @State private var edit = false
    @State private var deleting = false
    @State private var deleteSeries = false
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var duplicateDate = Date()
    @State private var choosingDuplicateDate = false
    @State private var error: String?
    @State private var attachmentPreview: AttachmentPreview?
    init(event: CalendarEvent, occurrenceStart: Date? = nil) { self.event = event; self.occurrenceStart = occurrenceStart }
    private var displayedStart: Date { occurrenceStart ?? event.startAt }
    private var displayedEnd: Date {
        var calendar = settings.calendar
        calendar.timeZone = TimeZone(identifier: event.timeZoneID) ?? calendar.timeZone
        return CalendarEngine.occurrenceEnd(event: event, start: displayedStart, calendar: calendar)
    }
    private var endText: String { event.isAllDay ? "全天" : settings.timeText(displayedStart) + " – " + settings.timeText(displayedEnd) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 15).fill(Color(hex: event.colorHex).opacity(0.14)).frame(width: 52, height: 52).overlay { Image(systemName: event.symbol.isEmpty ? "calendar" : event.symbol).font(.system(size: 22)).foregroundStyle(Color(hex: event.colorHex)) }
                            VStack(alignment: .leading, spacing: 5) { Text(event.category).font(.system(size: 11, weight: .medium)).foregroundStyle(Color(hex: event.colorHex)); Text(event.title).font(.system(size: 22, weight: .bold)) }
                            Spacer()
                            if event.status == "completed" { Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.green) }
                            if event.status == "cancelled" { Text("已取消").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted) }
                        }
                        Divider().overlay(Color.primary.opacity(0.04))
                        infoRow("calendar", settings.calendarText(displayedStart, format: "yyyy年M月d日 EEEE") + " · " + endText)
                        if event.recurrence != "none" { infoRow("repeat", CalendarEngine.recurrenceLabel(event)) }
                        if let folder = allCalendars.first(where: { $0.id == event.calendarID }) { infoRow(folder.symbol, folder.name, color: Color(hex: folder.colorHex)) }
                        if !event.location.isEmpty { infoRow("mappin.and.ellipse", event.location) }
                        if !event.reminderMinutes.isEmpty { infoRow("bell", event.reminderMinutes.map { $0 == 0 ? "准时提醒" : "提前 \($0) 分钟" }.joined(separator: "、")) }
                        if !event.participants.isEmpty { infoRow("person.2", event.participants) }
                        if !event.tags.isEmpty { infoRow("tag", event.tags) }
                        if !event.availability.isEmpty { infoRow("circle.lefthalf.filled", event.availability) }
                        if !event.privacy.isEmpty { infoRow(event.privacy == "私密" ? "lock" : "eye", event.privacy) }
                        if let habit = habits.first(where: { $0.id == event.linkedHabitID }) { NavigationLink { HabitDetailView(habit: habit) } label: { infoRow("leaf", "关联习惯：" + habit.title, color: Color(hex: habit.colorHex)) } }
                    }.appCard()
                    if !event.notes.isEmpty { VStack(alignment: .leading, spacing: 10) { SectionLabel(title: "备注"); Text(event.notes).font(.system(size: 14)).foregroundStyle(Palette.muted).frame(maxWidth: .infinity, alignment: .leading) }.appCard() }
                    if !event.attachmentPaths.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionLabel(title: "附件", detail: "\(event.attachmentPaths.count) 项")
                            ForEach(event.attachmentPaths, id: \.self) { path in
                                if let url = AttachmentStore.url(for: path) {
                                    HStack { Button { attachmentPreview = AttachmentPreview(url: url) } label: { Label(AttachmentStore.name(for: path), systemImage: "doc").font(.footnote).foregroundStyle(settings.accent).frame(maxWidth: .infinity, alignment: .leading) }; ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("分享附件") }.buttonStyle(.plain)
                                } else { Label(AttachmentStore.name(for: path) + "（文件已不可用）", systemImage: "doc.badge.ellipsis").font(.footnote).foregroundStyle(Palette.muted) }
                            }
                        }.appCard()
                    }
                    if let error { ErrorBanner(message: error) }
                    VStack(spacing: 11) {
                        PrimaryButton(title: event.status == "cancelled" ? "恢复日程" : (event.status == "completed" ? "标记为未完成" : "标记为已完成")) { event.status = event.status == "cancelled" || event.status == "completed" ? "scheduled" : "completed"; persist() }
                        HStack(spacing: 10) { Button { edit = true } label: { Label("编辑", systemImage: "pencil").frame(maxWidth: .infinity).frame(height: 44).background(Palette.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 14)) }; ShareLink(item: sharePayload, preview: SharePreview(event.title)) { Label("分享日程", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity).frame(height: 44).background(Palette.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 14)) } }.buttonStyle(.plain).font(.system(size: 13, weight: .medium))
                        Menu {
                            Button(event.status == "cancelled" ? "恢复日程" : (event.recurrence == "none" ? "取消日程" : "取消整个重复系列"), systemImage: event.status == "cancelled" ? "arrow.uturn.backward" : "xmark.circle") { event.status = event.status == "cancelled" ? "scheduled" : "cancelled"; persist() }
                            Button("复制到其他日期", systemImage: "doc.on.doc") { duplicateDate = settings.calendar.date(byAdding: .day, value: 1, to: displayedStart) ?? displayedStart; choosingDuplicateDate = true }
                            Button("转换为待办", systemImage: "checkmark.circle") { convertToTask() }
                            Button("导出为日历文件", systemImage: "calendar.badge.clock") { exportCalendar() }
                            Button("删除日程", systemImage: "trash", role: .destructive) { deleting = true }
                        } label: { Label("更多操作", systemImage: "ellipsis.circle").font(.system(size: 13)).foregroundStyle(Palette.muted).frame(maxWidth: .infinity).frame(height: 40) }
                    }.padding(.horizontal, 3)
                }.padding(18)
            }.scrollIndicators(.hidden).navigationTitle("日程详情").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
                .confirmationDialog("删除重复日程", isPresented: $deleting, titleVisibility: .visible) {
                    if event.recurrence != "none" { Button("仅删除这一次", role: .destructive) { deleteSeries = false; deleteSingleOccurrence() }; Button("删除整个系列", role: .destructive) { deleteSeries = true; deleteWholeSeries() } }
                    else { Button("删除日程", role: .destructive) { deleteWholeSeries() } }
                    Button("取消", role: .cancel) { }
                } message: { Text("已保存的提醒也会同步取消。") }
                .sheet(isPresented: $showShare) { if let shareURL { ActivityShareView(items: [shareURL]) } }
                .sheet(isPresented: $edit) { EventComposerView(event: event, startDate: displayedStart) }
                .sheet(item: $attachmentPreview) { selected in AttachmentPreviewView(url: selected.url).ignoresSafeArea(edges: .bottom) }
                .sheet(isPresented: $choosingDuplicateDate) {
                    NavigationStack {
                        DatePicker("复制到日期", selection: $duplicateDate, displayedComponents: .date).datePickerStyle(.graphical).padding(20)
                            .navigationTitle("复制日程").navigationBarTitleDisplayMode(.inline)
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { choosingDuplicateDate = false } }; ToolbarItem(placement: .confirmationAction) { Button("复制") { duplicateEvent() } } }
                    }.presentationDetents([.medium])
                }
        }
    }

    @Query private var allCalendars: [CalendarFolder]
    private var sharePayload: TransferableEvent { TransferableEvent(title: event.title, data: Data(ICSService.export(events: [event]).utf8)) }
    private func infoRow(_ symbol: String, _ text: String, color: Color = Palette.blue) -> some View { HStack(spacing: 13) { Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(color).frame(width: 22); Text(text).font(.system(size: 13)).foregroundStyle(.primary); Spacer() }.frame(maxWidth: .infinity, alignment: .leading) }
    private func persist() { do { event.updatedAt = .now; try context.save(); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) } } catch { self.error = error.localizedDescription; context.rollback() } }
    private func duplicateEvent() { _ = DataStore.duplicate(event: event, on: duplicateDate, context: context); do { try context.save(); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) }; choosingDuplicateDate = false; dismiss() } catch { context.rollback(); self.error = error.localizedDescription; choosingDuplicateDate = false } }
    private func convertToTask() {
        let task = TodoItem(title: event.title, dueAt: displayedStart, priority: 1); task.notes = event.notes; task.attachmentPaths = event.attachmentPaths; context.insert(task); event.linkedTaskID = task.id
        do { event.updatedAt = .now; try context.save(); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) }; nav.tab = .tasks; nav.presentation = .task(task) }
        catch { context.rollback(); self.error = error.localizedDescription }
    }
    private func exportCalendar() { guard let url = try? ICSService.eventFile(event) else { error = "无法生成日历文件。"; return }; shareURL = url; showShare = true }
    private func deleteSingleOccurrence() {
        event.excludedDates.append(displayedStart); event.updatedAt = .now
        do { try context.save(); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) }; dismiss() }
        catch { context.rollback(); self.error = error.localizedDescription }
    }
    private func deleteWholeSeries() { do { try DataStore.softDelete(event: event, context: context); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) }; dismiss() } catch { self.error = error.localizedDescription } }
}

struct SearchView: View {
    let events: [CalendarEvent]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Environment(CalendarNavigation.self) private var nav
    @Query private var tasks: [TodoItem]
    @Query private var calendars: [CalendarFolder]
    @Query private var goals: [Goal]
    @Query private var importantDates: [ImportantDate]
    @State private var query = ""
    @State private var history: [String] = UserDefaults.standard.stringArray(forKey: "search.history") ?? []
    @State private var filter = "全部"
    @State private var start = Calendar.current.date(byAdding: .year, value: -1, to: .now) ?? .distantPast
    @State private var end = Calendar.current.date(byAdding: .year, value: 2, to: .now) ?? .distantFuture
    @State private var calendarID: UUID?
    @State private var category = "全部"
    @State private var eventStatus = "all"

    private var searchTerm: String { query.trimmed }
    private var rangeStart: Date { settings.calendar.startOfDay(for: start) }
    private var rangeEnd: Date { settings.calendar.date(byAdding: .day, value: 1, to: settings.calendar.startOfDay(for: end)) ?? end }
    private var matchingEvents: [CalendarEvent] {
        events.filter { event in
            guard event.deletedAt == nil, calendarID == nil || event.calendarID == calendarID, category == "全部" || event.category == category, eventStatus == "all" || event.status == eventStatus else { return false }
            let matchesText = searchTerm.isEmpty || [event.title, event.notes, event.location, event.tags, event.participants].contains { $0.localizedCaseInsensitiveContains(searchTerm) }
            guard matchesText else { return false }
            if event.status == "cancelled" { return event.startAt < rangeEnd && event.endAt > rangeStart }
            return !CalendarEngine.occurrences(events: [event], from: rangeStart, to: rangeEnd, calendar: settings.calendar).isEmpty
        }.sorted { $0.startAt < $1.startAt }
    }
    private var matchingTasks: [TodoItem] { tasks.filter { $0.deletedAt == nil && (searchTerm.isEmpty || [$0.title, $0.notes, $0.tags].contains { $0.localizedCaseInsensitiveContains(searchTerm) }) } }
    private var matchingGoals: [Goal] { goals.filter { searchTerm.isEmpty || [$0.title, $0.notes].contains { $0.localizedCaseInsensitiveContains(searchTerm) } } }
    private var matchingDates: [ImportantDate] { importantDates.filter { searchTerm.isEmpty || $0.title.localizedCaseInsensitiveContains(searchTerm) } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(spacing: 9) { Image(systemName: "magnifyingglass").foregroundStyle(Palette.muted); TextField("搜索日程、待办、地点、标签…", text: $query).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search).onSubmit(saveHistory); if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.muted) }.accessibilityLabel("清除") } }
                    .padding(13).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 17)
                ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(["全部","日程","待办","项目","纪念日"], id: \.self) { value in Button(value) { filter = value }.font(.system(size: 12, weight: filter == value ? .semibold : .regular)).padding(.horizontal, 13).padding(.vertical, 8).background(filter == value ? settings.accent.opacity(0.13) : .white.opacity(0.65), in: Capsule()) } }; }.scrollIndicators(.hidden).padding(.horizontal, 17)
                if query.isEmpty {
                    VStack(alignment: .leading, spacing: 12) { SectionLabel(title: "最近搜索"); if history.isEmpty { EmptyState(symbol: "clock", title: "搜索历史保存在本机", message: "搜索标题、备注、地点、联系人和标签。") } else { ForEach(history, id: \.self) { item in Button { query = item } label: { Label(item, systemImage: "clock.arrow.circlepath").font(.system(size: 13)).foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading) } }; Button("清除搜索历史", role: .destructive) { history = []; UserDefaults.standard.removeObject(forKey: "search.history") } } }.appCard().padding(17)
                    Spacer()
                } else if visibleCount == 0 { Spacer(); EmptyState(symbol: "magnifyingglass", title: "没有找到匹配的内容", message: "检查拼写，或调整筛选条件。"); Spacer() }
                else {
                    ScrollView { VStack(spacing: 15) {
                        if filter == "全部" || filter == "日程" { resultSection("日程", count: matchingEvents.count) { ForEach(matchingEvents.prefix(40)) { event in Button { nav.selectedDate = settings.calendar.startOfDay(for: event.startAt); nav.presentation = .detail(event) } label: { resultRow(event.title, subtitle: settings.calendarText(event.startAt, format: "M月d日") + " " + settings.timeText(event.startAt) + (event.location.isEmpty ? "" : " · " + event.location), color: Color(hex: event.colorHex), symbol: event.symbol) } }.buttonStyle(.plain) } }
                        if filter == "全部" || filter == "待办" { resultSection("待办", count: matchingTasks.count) { ForEach(matchingTasks.prefix(40)) { item in Button { nav.presentation = .task(item) } label: { resultRow(item.title, subtitle: item.dueAt.map { settings.calendarText($0, format: "M月d日") } ?? "没有截止日期", color: item.isCompleted ? Palette.green : Palette.purple, symbol: item.isCompleted ? "checkmark.circle.fill" : "circle") } }.buttonStyle(.plain) } }
                        if filter == "全部" || filter == "项目" { resultSection("目标与项目", count: matchingGoals.count) { ForEach(matchingGoals) { goal in Button { nav.tab = .profile; nav.profileDestination = .goals; nav.presentation = nil } label: { resultRow(goal.title, subtitle: goal.dueAt.formatted(date: .abbreviated, time: .omitted), color: Color(hex: goal.colorHex), symbol: "flag") } }.buttonStyle(.plain) } }
                        if filter == "全部" || filter == "纪念日" { resultSection("重要日期", count: matchingDates.count) { ForEach(matchingDates) { date in resultRow(date.title, subtitle: date.date.formatted(date: .abbreviated, time: .omitted), color: Color(hex: date.colorHex), symbol: date.symbol) } } }
                    }.padding(17) }.scrollIndicators(.hidden).onChange(of: query) { _, value in if value.trimmed.count >= 2 { saveHistory() } }
                }
            }.navigationTitle("搜索").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .topBarLeading) { Button("关闭") { dismiss() } }; ToolbarItem(placement: .topBarTrailing) { Menu { DatePicker("起始日期", selection: $start, displayedComponents: .date); DatePicker("结束日期", selection: $end, in: start..., displayedComponents: .date); Picker("日历", selection: $calendarID) { Text("所有日历").tag(Optional<UUID>.none); ForEach(calendars) { Text($0.name).tag(Optional($0.id)) } }; Picker("分类", selection: $category) { ForEach(["全部","工作","会议","学习","生活","运动","旅行","重要"], id: \.self) { Text($0).tag($0) } }; Picker("日程状态", selection: $eventStatus) { Text("所有状态").tag("all"); Text("未完成").tag("scheduled"); Text("已完成").tag("completed"); Text("已取消").tag("cancelled") } } label: { Image(systemName: "line.3.horizontal.decrease.circle") }.accessibilityLabel("筛选搜索结果") } }
        }
    }
    private var visibleCount: Int { (filter == "全部" || filter == "日程" ? matchingEvents.count : 0) + (filter == "全部" || filter == "待办" ? matchingTasks.count : 0) + (filter == "全部" || filter == "项目" ? matchingGoals.count : 0) + (filter == "全部" || filter == "纪念日" ? matchingDates.count : 0) }
    @ViewBuilder private func resultSection<Content: View>(_ title: String, count: Int, @ViewBuilder content: () -> Content) -> some View { if count > 0 { VStack(alignment: .leading, spacing: 12) { SectionLabel(title: title, detail: "\(count) 项"); content() }.appCard() } }
    private func resultRow(_ title: String, subtitle: String, color: Color, symbol: String) -> some View { HStack(spacing: 11) { Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(color).frame(width: 29, height: 29).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 9)); VStack(alignment: .leading, spacing: 3) { Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.primary).lineLimit(1); Text(subtitle).font(.system(size: 10)).foregroundStyle(Palette.muted).lineLimit(1) }; Spacer(); Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(Palette.muted) }.padding(.vertical, 5) }
    private func saveHistory() { guard query.trimmed.count >= 2 else { return }; history.removeAll { $0 == query.trimmed }; history.insert(query.trimmed, at: 0); history = Array(history.prefix(8)); UserDefaults.standard.set(history, forKey: "search.history") }
}

struct ICSImportView: View {
    var sourceURL: URL? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var importing = false
    @State private var outcome: String?
    @State private var error: String?
    var body: some View {
        NavigationStack { VStack(spacing: 18) {
            Image(systemName: "calendar.badge.clock").font(.system(size: 45)).foregroundStyle(Palette.blue)
            Text("导入日历文件").font(.title3.bold())
            Text("选择 .ics 文件。导入前会先检查文件格式；不支持的重复规则会显示错误。相同 UID 会更新已有日程，不会新增副本。") .font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            if let sourceURL { Label(sourceURL.lastPathComponent, systemImage: "doc").font(.footnote).lineLimit(2); PrimaryButton(title: "导入此文件") { importFile(.success([sourceURL])) }.disabled(outcome != nil) }
            if let outcome { Label(outcome, systemImage: "checkmark.circle.fill").foregroundStyle(Palette.green).font(.footnote) }
            if let error { ErrorBanner(message: error) }
            PrimaryButton(title: sourceURL == nil ? "选择 ICS 文件" : "选择其它 ICS 文件") { importing = true }
            if outcome != nil { Button("完成") { dismiss() } }
            Spacer()
        }.padding(24).navigationTitle("导入日历").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .topBarLeading) { Button("关闭") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "ics") ?? .data, .plainText], allowsMultipleSelection: false) { result in importFile(result) }
        }
    }
    private func importFile(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { throw NSError(domain: "ICS", code: 1, userInfo: [NSLocalizedDescriptionKey: "请选一个 .ics 文件。"]) }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            guard data.count <= 10 * 1024 * 1024, let text = String(data: data, encoding: .utf8) else { throw NSError(domain: "ICS", code: 2, userInfo: [NSLocalizedDescriptionKey: "文件超过 10 MB，或不是有效的 UTF-8 日历文件。"] ) }
            let imported = try ICSService.importEvents(from: text, into: context)
            WidgetBridge.update(context: context)
            Task { await NotificationService.shared.reschedule(context: context) }
            outcome = "成功导入或更新 \(imported) 个日程"; error = nil
        } catch { self.error = error.localizedDescription }
    }
}

struct ActivityShareView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) { }
}

struct TransferableEvent: Transferable {
    var title: String
    var data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: UTType(filenameExtension: "ics") ?? .data) { $0.data }
            .suggestedFileName("时序日程.ics")
    }
}

