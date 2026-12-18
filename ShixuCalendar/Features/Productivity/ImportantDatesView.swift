import SwiftUI
import SwiftData

enum ImportantDateMath {
    static func nextDate(for date: Date, yearly: Bool, isLunar: Bool = false, now: Date = Date(), calendar: Calendar = .current) -> Date {
        guard yearly else { return date }
        if isLunar {
            var lunar = Calendar(identifier: .chinese)
            lunar.timeZone = calendar.timeZone
            let target = lunar.dateComponents([.month, .day], from: date)
            let targetMonth = target.month ?? 1
            let targetDay = target.day ?? 1
            let startOfToday = calendar.startOfDay(for: now)
            for offset in 0...400 {
                guard let candidate = calendar.date(byAdding: .day, value: offset, to: startOfToday) else { continue }
                let parts = lunar.dateComponents([.month, .day, .isLeapMonth], from: candidate)
                guard parts.isLeapMonth != true, parts.month == targetMonth else { continue }
                if parts.day == targetDay { return candidate }
                if targetDay == 30, parts.day == 29,
                   let tomorrow = calendar.date(byAdding: .day, value: 1, to: candidate),
                   lunar.component(.day, from: tomorrow) == 1 {
                    return candidate
                }
            }
            return date
        }
        let original = calendar.dateComponents([.month, .day], from: date); let year = calendar.component(.year, from: now)
        func anniversary(_ year: Int) -> Date { let first = calendar.date(from: DateComponents(year: year, month: original.month ?? 1, day: 1)) ?? now; let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 28; return calendar.date(from: DateComponents(year: year, month: original.month ?? 1, day: min(original.day ?? 1, count))) ?? now }
        let candidate = anniversary(year); return candidate >= calendar.startOfDay(for: now) ? candidate : anniversary(year + 1)
    }
    static func days(for date: ImportantDate, now: Date = Date(), calendar: Calendar = .current) -> Int { let target = nextDate(for: date.date, yearly: date.repeatsYearly, isLunar: date.isLunar, now: now, calendar: calendar); return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: target)).day ?? 0 }
}

struct ImportantDatesView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query private var dates: [ImportantDate]
    @State private var showEditor = false
    @State private var editing: ImportantDate?
    @State private var deleting: ImportantDate?
    @State private var error: String?
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 6) { Text("值得期待，也值得铭记").font(.system(size: 23, weight: .bold)); Text("生日、纪念日和每一个重要的约定").font(.system(size: 13)).foregroundStyle(Palette.muted) }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                if dates.isEmpty { EmptyState(symbol: "gift", title: "下一份期待，是什么？", message: "点击 +，保存一个重要的日子").appCard() }
                ForEach(dates.sorted { ImportantDateMath.days(for: $0, calendar: settings.calendar) < ImportantDateMath.days(for: $1, calendar: settings.calendar) }) { date in
                    let days = ImportantDateMath.days(for: date, calendar: settings.calendar)
                    Button { editing = date; showEditor = true } label: {
                        HStack(spacing: 15) {
                            Image(systemName: date.symbol).font(.system(size: 28)).foregroundStyle(Color(hex: date.colorHex).gradient).frame(width: 58, height: 65).background(Color(hex: date.colorHex).opacity(0.1), in: RoundedRectangle(cornerRadius: 17))
                            VStack(alignment: .leading, spacing: 8) { Text(date.isPrivate ? "重要纪念日" : date.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.primary); Text(ImportantDateMath.nextDate(for: date.date, yearly: date.repeatsYearly, isLunar: date.isLunar, calendar: settings.calendar).formatted(date: .long, time: .omitted)).font(.system(size: 11)).foregroundStyle(Palette.muted); if date.repeatsYearly { Text(date.isLunar ? "农历每年重复 · \(CalendarEngine.lunarText(for: date.date, calendar: settings.calendar, fullDate: true))" : "每年重复").font(.system(size: 10)).foregroundStyle(Color(hex: date.colorHex)) } }; Spacer()
                            VStack(alignment: .trailing, spacing: 4) { Text(days == 0 ? "今天" : "\(abs(days))").font(.system(size: 30, weight: .light, design: .rounded)).foregroundStyle(Color(hex: date.colorHex)); if days != 0 { Text(days > 0 ? "天后" : "天前").font(.system(size: 11)).foregroundStyle(Palette.muted) } }
                        }.appCard()
                    }.buttonStyle(.plain).contextMenu { Button("编辑", systemImage: "pencil") { editing = date; showEditor = true }; Button("删除", systemImage: "trash", role: .destructive) { deleting = date } }
                }
                if let error { ErrorBanner(message: error) }
            }.padding(20)
        }.pageBackground().navigationTitle("重要日子").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { AddButton { editing = nil; showEditor = true } } }
            .sheet(isPresented: $showEditor) { ImportantDateEditorView(item: editing) }
            .alert("删除这个重要日期？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) { Button("取消", role: .cancel) { deleting = nil }; Button("删除", role: .destructive) { if let deleting { context.delete(deleting); do { try DataStore.save(context: context); Task { await NotificationService.shared.reschedule(context: context) } } catch { self.error = error.localizedDescription } }; deleting = nil } }
    }
}

struct ImportantDateEditorView: View {
    var item: ImportantDate? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @State private var loaded = false
    @State private var title = ""
    @State private var date = Date()
    @State private var yearly = true
    @State private var isLunar = false
    @State private var symbol = "gift.fill"
    @State private var color = "FF9DB7"
    @State private var reminderDays = 1
    @State private var isPrivate = false
    @State private var error: String?
    var body: some View {
        NavigationStack { Form { Section { TextField("重要日子的名字", text: $title); DatePicker("日期", selection: $date, displayedComponents: .date); Toggle("每年重复", isOn: $yearly); if yearly { Toggle("按农历计算", isOn: $isLunar); if isLunar { Text("对应农历：\(CalendarEngine.lunarText(for: date, calendar: settings.calendar, fullDate: true))").font(.caption).foregroundStyle(settings.accent) } }; Picker("图标", selection: $symbol) { Label("生日", systemImage: "birthday.cake.fill").tag("birthday.cake.fill"); Label("纪念日", systemImage: "heart.fill").tag("heart.fill"); Label("倒计时", systemImage: "hourglass").tag("hourglass"); Label("旅行", systemImage: "airplane").tag("airplane"); Label("礼物", systemImage: "gift.fill").tag("gift.fill") }; ColorPickerRow(hex: $color) }; Section { Picker("提前提醒", selection: $reminderDays) { Text("不提醒").tag(-1); Text("当天").tag(0); Text("提前 1 天").tag(1); Text("提前 3 天").tag(3); Text("提前 7 天").tag(7); Text("提前 30 天").tag(30) }; Toggle("隐藏敏感名称", isOn: $isPrivate); Text("提醒时间为上午 9 点。公历 2 月 29 日在非闰年按 2 月最后一天计算；农历三十在小月按廿九计算。").font(.caption).foregroundStyle(.secondary) }; if let error { ErrorBanner(message: error) } }.scrollContentBackground(.hidden).pageBackground().navigationTitle(item == nil ? "新建重要日期" : "编辑重要日期").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("保存", action: save) } } }.onAppear { guard !loaded else { return }; loaded = true; if let item { title = item.title; date = item.date; yearly = item.repeatsYearly; isLunar = item.isLunar; symbol = item.symbol; color = item.colorHex; reminderDays = item.reminderDays; isPrivate = item.isPrivate } }
    }
    private func save() { guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { error = "请填写日期名称"; return }; let entry = item ?? ImportantDate(title: title, date: date); if item == nil { context.insert(entry) }; entry.title = title; entry.date = date; entry.repeatsYearly = yearly; entry.isLunar = yearly && isLunar; entry.symbol = symbol; entry.colorHex = color; entry.reminderDays = reminderDays; entry.isPrivate = isPrivate; do { try DataStore.save(context: context); Task { await NotificationService.shared.reschedule(context: context, requestPermissionIfNeeded: reminderDays >= 0) }; dismiss() } catch { self.error = error.localizedDescription } }
}
