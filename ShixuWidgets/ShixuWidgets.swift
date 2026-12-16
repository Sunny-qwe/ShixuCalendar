import SwiftUI
import WidgetKit

struct CalendarEntry: TimelineEntry { let date: Date; let snapshot: WidgetSnapshot? }
struct CalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalendarEntry { CalendarEntry(date: .now, snapshot: WidgetSnapshot(updatedAt: .now, date: .now, weekday: "周四", dayNumber: 19, todayEvents: [WidgetEvent(id: "demo", title: "项目需求评审会议", startAt: .now.addingTimeInterval(3600), endAt: .now.addingTimeInterval(7200), colorHex: "3978FF")], nextSpecialTitle: "生日", nextSpecialDate: .now.addingTimeInterval(86400 * 32), nextSpecialDays: 32)) }
    func getSnapshot(in context: Context, completion: @escaping (CalendarEntry) -> Void) { completion(CalendarEntry(date: .now, snapshot: Self.snapshot(for: .now))) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarEntry>) -> Void) {
        let date = Date(); var entries = [CalendarEntry(date: date, snapshot: Self.snapshot(for: date))]
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: Self.read()?.timeZoneID ?? TimeZone.current.identifier) ?? .current
        for offset in 1...7 { if let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) { entries.append(CalendarEntry(date: day, snapshot: Self.snapshot(for: day))) } }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
    static func read() -> WidgetSnapshot? {
        guard let data = UserDefaults(suiteName: "group.com.shixu.calendar")?.data(forKey: "todaySnapshot") else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
    static func snapshot(for date: Date) -> WidgetSnapshot? {
        guard var snapshot = read() else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.locale = Locale(identifier: "zh_CN"); calendar.timeZone = TimeZone(identifier: snapshot.timeZoneID) ?? .current
        let start = calendar.startOfDay(for: date); let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        let events = snapshot.scheduledEvents.filter { $0.startAt < end && $0.endAt > start }
        snapshot.todayEvents = Array(events.prefix(3)); snapshot.todayCount = events.count; snapshot.date = date
        snapshot.dayNumber = calendar.component(.day, from: date); snapshot.weekday = calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]
        if let special = snapshot.nextSpecialDate {
            if calendar.startOfDay(for: special) < start { snapshot.nextSpecialTitle = nil; snapshot.nextSpecialDate = nil; snapshot.nextSpecialDays = nil }
            else { snapshot.nextSpecialDays = max(0, calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: special)).day ?? 0) }
        }
        return snapshot
    }
}

@main struct ShixuCalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShixuCalendarWidget", provider: CalendarProvider()) { entry in CalendarWidgetView(entry: entry) }
            .configurationDisplayName("今日行程").description("查看今天的日程和重要倒计时。").supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct CalendarWidgetView: View {
    let entry: CalendarEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    private var color: Color { Color(hex: "3978FF") }
    private var cardBackground: Color { scheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.72) }
    private func formatted(_ date: Date, time: Bool) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "zh_CN"); formatter.timeZone = TimeZone(identifier: entry.snapshot?.timeZoneID ?? TimeZone.current.identifier)
        formatter.dateFormat = time ? (entry.snapshot?.use24Hour == false ? "a h:mm" : "HH:mm") : "M月"
        return formatter.string(from: date)
    }
    var body: some View {
        Group {
            if family == .accessoryRectangular { lockscreen }
            else if family == .systemSmall { small }
            else { medium }
        }.widgetURL(URL(string: "shixu://today")).containerBackground(for: .widget) {
            if family == .accessoryRectangular { Color.clear }
            else { LinearGradient(colors: scheme == .dark ? [Color(hex: "1D2335"), Color(hex: "29223C")] : [Color(hex: "EAF0FF"), Color(hex: "F3E9FF")], startPoint: .topLeading, endPoint: .bottomTrailing) }
        }
    }
    private var small: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Text(String(entry.snapshot?.dayNumber ?? Calendar.current.component(.day, from: entry.date))).font(.system(size: 34, weight: .bold)).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 2) { Text(entry.snapshot?.weekday ?? "今天").font(.system(size: 13, weight: .semibold)); Text(formatted(entry.date, time: false)).font(.caption2).foregroundStyle(.secondary) }
                Spacer()
                Image(systemName: "calendar").font(.title3).foregroundStyle(color)
            }
            if let event = entry.snapshot?.todayEvents.first {
                HStack(spacing: 7) { Capsule().fill(Color(hex: event.colorHex)).frame(width: 4); VStack(alignment: .leading, spacing: 3) { Text(formatted(event.startAt, time: true)).font(.caption2).foregroundStyle(.secondary); Text(event.title).font(.system(size: 12, weight: .medium)).lineLimit(2) } }
            } else { Text("今天暂时没有安排").font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.padding(15)
    }
    private var medium: some View {
        HStack(spacing: 12) {
            VStack(spacing: 3) { Text(entry.snapshot?.weekday ?? "今天").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.muted); Text(String(entry.snapshot?.dayNumber ?? Calendar.current.component(.day, from: entry.date))).font(.system(size: 43, weight: .bold)); Text(formatted(entry.date, time: false)).font(.caption2).foregroundStyle(Palette.muted) }.frame(width: 63).padding(9).background(cardBackground, in: RoundedRectangle(cornerRadius: 19))
            VStack(alignment: .leading, spacing: 8) {
                Text("今天 · \(entry.snapshot?.todayCount ?? entry.snapshot?.todayEvents.count ?? 0)项").font(.system(size: 14, weight: .semibold))
                if let events = entry.snapshot?.todayEvents, !events.isEmpty {
                    ForEach(events.prefix(3)) { item in HStack(spacing: 7) { RoundedRectangle(cornerRadius: 2).fill(Color(hex: item.colorHex)).frame(width: 3, height: 21); VStack(alignment: .leading, spacing: 1) { Text(item.title).font(.system(size: 11, weight: .medium)).lineLimit(1); Text(formatted(item.startAt, time: true)).font(.system(size: 10)).foregroundStyle(Palette.muted) } } }
                } else { Text("把时间留给重要的事情").font(.caption).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let title = entry.snapshot?.nextSpecialTitle, let days = entry.snapshot?.nextSpecialDays {
                VStack(spacing: 5) { Image(systemName: "gift.fill").font(.title2).foregroundStyle(Palette.pink); Text("\(days)天后").font(.system(size: 16, weight: .bold)); Text(title).font(.caption2).lineLimit(1).foregroundStyle(.secondary) }.frame(width: 76).padding(9).background(cardBackground, in: RoundedRectangle(cornerRadius: 19))
            }
        }.padding(15)
    }
    private var lockscreen: some View {
        HStack { Image(systemName: "calendar"); VStack(alignment: .leading) { Text("时序 Calendar").font(.caption.bold()); Text(entry.snapshot?.todayEvents.first?.title ?? "今天还没有日程").lineLimit(1).font(.caption2) }; Spacer(); Text(entry.snapshot?.todayEvents.first.map { formatted($0.startAt, time: true) } ?? "今天").font(.caption2) }
    }
}

private enum Palette {
    static let muted = Color(hex: "858BA5")
    static let pink = Color(hex: "FF9DB7")
}
private extension Color { init(hex: String) { let n = UInt64(hex, radix: 16) ?? 0x3978FF; self.init(.sRGB, red: Double((n >> 16) & 255)/255, green: Double((n >> 8) & 255)/255, blue: Double(n & 255)/255, opacity: 1) } }
