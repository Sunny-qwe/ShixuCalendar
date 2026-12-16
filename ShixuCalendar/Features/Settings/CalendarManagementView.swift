import SwiftUI
import SwiftData

struct CalendarManagementView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CalendarFolder.createdAt) private var calendars: [CalendarFolder]
    @State private var editing: CalendarFolder?
    @State private var adding = false
    @State private var errorMessage: String?
    var body: some View {
        ScrollView { VStack(spacing: 13) {
            if let errorMessage { ErrorBanner(message: errorMessage) }
            ForEach(calendars) { calendar in
                HStack(spacing: 13) {
                    Image(systemName: calendar.symbol).foregroundStyle(Color(hex: calendar.colorHex)).font(.title3).frame(width: 31, height: 37)
                    if calendar.subscriptionURL.isEmpty {
                        Button { editing = calendar } label: { calendarLabel(calendar) }.buttonStyle(.plain)
                    } else {
                        NavigationLink { CalendarSubscriptionsView() } label: { calendarLabel(calendar) }.buttonStyle(.plain)
                    }
                    Toggle("显示\(calendar.name)", isOn: Binding(get: { calendar.isVisible }, set: { value in calendar.isVisible = value; calendar.updatedAt = .now; persist() })).labelsHidden()
                }.appCard()
            }
            Button { adding = true } label: { Label("添加日历", systemImage: "plus.circle.fill").frame(maxWidth: .infinity).padding(16) }.appCard(padding: 0)
            Text("关闭显示不会删除日程。点按普通日历名称可编辑；订阅日历进入订阅管理刷新或取消。").font(.footnote).foregroundStyle(Palette.muted).padding(4)
        }.padding(20) }.pageBackground().navigationTitle("日历管理").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $adding) { CalendarFolderEditor() }
            .sheet(item: $editing) { CalendarFolderEditor(calendar: $0) }
    }
    private func calendarLabel(_ calendar: CalendarFolder) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(calendar.name).font(.system(size: 16, weight: .medium))
            if !calendar.subscriptionURL.isEmpty { Text("订阅日历").font(.caption2).foregroundStyle(Palette.muted) }
            else if calendar.isDefault { Text("默认日历").font(.caption2).foregroundStyle(Palette.muted) }
        }.foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func persist() { do { try context.save(); WidgetBridge.update(context: context) } catch { errorMessage = error.localizedDescription } }
}

struct CalendarFolderEditor: View {
    var calendar: CalendarFolder?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var calendars: [CalendarFolder]
    @Query private var events: [CalendarEvent]
    @State private var name = ""
    @State private var colorHex = "3978FF"
    @State private var symbol = "calendar"
    @State private var defaultReminder = 15
    @State private var isDefault = false
    @State private var privacy = "private"
    @State private var confirmDelete = false
    @State private var errorMessage: String?
    private let symbols = ["calendar", "person", "briefcase", "book", "house", "figure.run", "gift", "airplane"]
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("日历名称", text: $name); ColorPickerRow(hex: $colorHex); Picker("图标", selection: $symbol) { ForEach(symbols, id: \.self) { Label($0, systemImage: $0).tag($0) } } }
                Section { Toggle("设为默认日历", isOn: $isDefault); Picker("默认提醒", selection: $defaultReminder) { Text("不提醒").tag(-1); ForEach([0,5,10,15,30,60,1440], id: \.self) { Text($0 == 0 ? "准时" : "提前 \(NotificationService.reminderLabel($0))").tag($0) } }; Picker("默认隐私", selection: $privacy) { Text("私密").tag("private"); Text("默认").tag("default"); Text("仅忙闲").tag("busy") } }
                if let errorMessage { Section { ErrorBanner(message: errorMessage) } }
                if let calendar, calendar.subscriptionURL.isEmpty {
                    Section {
                        if UserDefaults.standard.string(forKey: "share.\(calendar.id.uuidString)") != nil { Text("请先在共享日历中撤销共享，再删除此日历。").font(.caption).foregroundStyle(.secondary) }
                        else { Button("删除日历", role: .destructive) { confirmDelete = true } }
                    }
                }
            }.scrollContentBackground(.hidden).pageBackground().navigationTitle(calendar == nil ? "新建日历" : "编辑日历").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }; ToolbarItem(placement: .topBarTrailing) { Button("保存", action: save).fontWeight(.semibold) } }
                .onAppear { guard let calendar else { return }; name = calendar.name; colorHex = calendar.colorHex; symbol = calendar.symbol; defaultReminder = calendar.defaultReminder; isDefault = calendar.isDefault; privacy = calendar.privacy }
                .confirmationDialog("删除日历后，所属日程将保留为未分类。", isPresented: $confirmDelete, titleVisibility: .visible) { Button("删除日历", role: .destructive) { guard let calendar else { return }; for event in events where event.calendarID == calendar.id { event.calendarID = nil; event.updatedAt = .now }; context.delete(calendar); do { try context.save(); WidgetBridge.update(context: context); dismiss() } catch { errorMessage = error.localizedDescription } } }
        }
    }
    private func save() {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines); guard !title.isEmpty else { errorMessage = "请输入日历名称"; return }
        let item = calendar ?? CalendarFolder(name: title, colorHex: colorHex)
        if calendar == nil { context.insert(item) }
        item.name = title; item.colorHex = colorHex; item.symbol = symbol; item.defaultReminder = defaultReminder; item.privacy = privacy; item.isDefault = isDefault; item.updatedAt = .now
        if isDefault { for other in calendars where other.id != item.id { other.isDefault = false } }
        do { try context.save(); WidgetBridge.update(context: context); dismiss() } catch { errorMessage = error.localizedDescription }
    }
}
