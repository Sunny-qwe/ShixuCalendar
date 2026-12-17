import SwiftUI

struct HolidaySummaryView: View {
    let date: Date
    @EnvironmentObject private var settings: AppSettings
    @State private var showingDetails = false

    private var holidays: [CalendarHoliday] { HolidayEngine.holidays(on: date, calendar: settings.calendar) }
    private var statutory: StatutoryDayKind? { HolidayEngine.statutoryKind(on: date, calendar: settings.calendar) }

    var body: some View {
        if settings.showHolidays && (!holidays.isEmpty || statutory != nil) {
            Button { showingDetails = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "gift.fill").foregroundStyle(settings.accent)
                    if let statutory {
                        Text(statutory.badge).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(statutory == .rest ? Palette.danger : Palette.muted, in: RoundedRectangle(cornerRadius: 5))
                    }
                    Text(([statutory?.label].compactMap { $0 } + holidays.map(\.name)).joined(separator: "、"))
                        .font(.system(size: 13, weight: .semibold)).lineLimit(2)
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

    private var holidays: [CalendarHoliday] { HolidayEngine.holidays(on: date, calendar: settings.calendar) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(settings.calendarText(date, format: "yyyy年M月d日 EEEE")).font(.headline)
                    if settings.showLunar { Text("农历" + CalendarEngine.lunarText(for: date, calendar: settings.calendar, fullDate: true)).foregroundStyle(.secondary) }
                }
                Section("当天节日") {
                    ForEach(holidays) { holiday in
                        Text(holiday.name).font(.subheadline.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 3)
                    }
                    if holidays.isEmpty { Text("当天没有节日").foregroundStyle(.secondary) }
                }
            }.navigationTitle("节日").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
