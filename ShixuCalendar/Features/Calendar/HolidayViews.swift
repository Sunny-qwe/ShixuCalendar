import SwiftUI

struct HolidaySummaryView: View {
    let date: Date
    @EnvironmentObject private var settings: AppSettings
    @State private var showingDetails = false

    private var holidays: [CalendarHoliday] { HolidayEngine.holidays(on: date, calendar: settings.calendar) }
    private var hasSnapshot: Bool { HolidayEngine.hasSnapshot(for: settings.calendar.component(.year, from: date)) }

    var body: some View {
        if settings.showHolidays && (!holidays.isEmpty || !hasSnapshot) {
            Button { showingDetails = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "globe.asia.australia.fill").foregroundStyle(settings.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(holidays.first?.name ?? "查看节日覆盖范围").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text("中国与世界 · \(holidays.count) 项节日 / 纪念日").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.muted)
                }.foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading).appCard(padding: 12)
            }.buttonStyle(.plain).accessibilityIdentifier("calendar.holidaySummary")
                .sheet(isPresented: $showingDetails) { HolidayDetailsView(date: date) }
        }
    }
}

struct HolidayDetailsView: View {
    let date: Date
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var holidays: [CalendarHoliday] { HolidayEngine.holidays(on: date, calendar: settings.calendar) }
    private var filtered: [CalendarHoliday] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? holidays : holidays.filter {
            ($0.name + " " + $0.country + " " + $0.scope).localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(settings.calendarText(date, format: "yyyy年M月d日 EEEE")).font(.headline)
                    if settings.showLunar { Text("农历" + CalendarEngine.lunarText(for: date, calendar: settings.calendar, fullDate: true)).foregroundStyle(.secondary) }
                }
                Section("当天节日 · \(holidays.count) 项") {
                    ForEach(filtered) { holiday in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(holiday.name).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                            Text(holiday.scope).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.padding(.vertical, 3)
                    }
                    if filtered.isEmpty { Text(search.isEmpty ? "内置数据中没有当天节日" : "没有匹配的节日或地区").foregroundStyle(.secondary) }
                }
                Section("数据范围与来源") {
                    if let catalog = HolidayEngine.catalog {
                        Text("各国节日：\(String(catalog.startYear))–\(String(catalog.endYear)) 年，\(catalog.countries.count) 个国家和地区，含 \(catalog.subdivisionCount) 个地区的规则。").font(.footnote)
                    }
                    if !HolidayEngine.hasSnapshot(for: settings.calendar.component(.year, from: date)) {
                        Text("所选年份缺少各国节日数据；当前仅显示按规则计算的传统节日、民俗节日和国际纪念日。").font(.footnote).foregroundStyle(.orange)
                    }
                    Text("节日不等于当地全民放假；地区、宗教与可选假日已分别标注。部分名称保留来源语言，标有预计的日期须以当地公告为准。未来临时调整需更新数据。").font(.footnote).foregroundStyle(.secondary)
                    Text("国际日和国际周按当前目录计算；早年日期不代表该纪念日当时已设立。各地母亲节、父亲节及宗教节日可能采用不同日期。").font(.footnote).foregroundStyle(.secondary)
                    Link("各国节日：python-holidays（MIT）", destination: URL(string: "https://github.com/vacanza/holidays")!)
                    Link("国际日与国际周：联合国目录", destination: URL(string: "https://www.un.org/zh/observances/list-days-weeks")!)
                }
            }.searchable(text: $search, prompt: "搜索节日、国家或地区代码")
                .navigationTitle("中国与世界节日").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
