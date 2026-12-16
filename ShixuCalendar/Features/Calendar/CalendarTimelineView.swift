import SwiftUI
import SwiftData

struct CalendarTimelineView: View {
    let events: [CalendarEvent]
    @Environment(CalendarNavigation.self) private var nav
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    @Query private var calendars: [CalendarFolder]
    @Query private var tasks: [TodoItem]
    @Query private var habitEntries: [HabitEntry]
    @Query private var habits: [Habit]
    @State private var moveTarget: EventOccurrence?
    @State private var pendingMove: Date?
    @State private var showMoveOptions = false
    @State private var resizeTarget: EventOccurrence?
    @State private var pendingResizeMinutes = 0
    @State private var showResizeOptions = false
    @State private var showingDatePicker = false
    @State private var jumpDate = Date()

    private var days: [Date] {
        switch nav.mode {
        case .day: return [settings.calendar.startOfDay(for: nav.selectedDate)]
        case .multiDay: return (0..<nav.visibleDayCount).compactMap { settings.calendar.date(byAdding: .day, value: $0, to: settings.calendar.startOfDay(for: nav.selectedDate)) }
        default: return CalendarEngine.weekDays(containing: nav.selectedDate, calendar: settings.calendar)
        }
    }
    private var visibleEvents: [CalendarEvent] {
        let hidden = Set(calendars.filter { !$0.isVisible }.map(\.id))
        return events.filter { $0.deletedAt == nil && $0.status != "cancelled" && !$0.calendarID.map(hidden.contains, default: false) && (nav.selectedCalendarID == nil || $0.calendarID == nav.selectedCalendarID) && (nav.selectedCategory == "全部" || $0.category == nav.selectedCategory) && (nav.showCompleted || $0.status != "completed") }
    }
    private var occurrences: [EventOccurrence] {
        guard let first = days.first, let last = days.last else { return [] }
        let end = settings.calendar.date(byAdding: .day, value: 1, to: last) ?? last
        return CalendarEngine.occurrences(events: visibleEvents, from: first, to: end, calendar: settings.calendar)
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "视图") { HStack(spacing: 18) { Button { nav.presentation = .search } label: { Image(systemName: "magnifyingglass").foregroundStyle(.primary) }.accessibilityLabel("搜索"); AddButton { nav.presentation = .event(nil, nav.selectedDate) } } }
            viewSelector.padding(.horizontal, 18).padding(.bottom, 12)
            dateNavigation.padding(.horizontal, 18).padding(.bottom, 10)
            if nav.mode == .agenda || nav.mode == .timeline { agendaList }
            else { timeGrid }
        }
        .sheet(isPresented: $showingDatePicker) { dateJumpSheet }
        .confirmationDialog("移动重复日程", isPresented: $showMoveOptions, titleVisibility: .visible) {
            Button("仅移动这一次") { confirmMove(single: true) }
            Button("移动整个重复系列") { confirmMove(single: false) }
            Button("取消", role: .cancel) { moveTarget = nil; pendingMove = nil }
        } message: { Text("选择本次修改的影响范围。") }
        .confirmationDialog("调整重复日程时长", isPresented: $showResizeOptions, titleVisibility: .visible) {
            Button("仅调整这一次") { confirmResize(single: true) }
            Button("调整整个重复系列") { confirmResize(single: false) }
            Button("取消", role: .cancel) { resizeTarget = nil; pendingResizeMinutes = 0 }
        }
    }

    private var viewSelector: some View {
        HStack(spacing: 2) {
            ForEach([CalendarViewMode.day, .week, .month, .year], id: \.self) { mode in
                Button { nav.mode = mode } label: { Text(mode.rawValue).font(.system(size: 14, weight: nav.mode == mode ? .semibold : .regular)).frame(maxWidth: .infinity).frame(height: 35).foregroundStyle(.primary).background(nav.mode == mode ? settings.accent.opacity(0.11) : .clear, in: Capsule()) }.buttonStyle(.plain)
            }
            Menu {
                Button("议程列表") { nav.mode = .agenda }
                Button("综合时间线") { nav.mode = .timeline }
                ForEach([2,3,4,5,7], id: \.self) { n in Button("连续 \(n) 天") { nav.visibleDayCount = n; nav.mode = .multiDay } }
                Divider()
                Toggle("显示已完成日程", isOn: Binding(get: { nav.showCompleted }, set: { nav.showCompleted = $0 }))
                Button("管理可见日历") { nav.presentation = .calendars }
            } label: { Image(systemName: "ellipsis").frame(width: 34, height: 35) }.accessibilityLabel("更多视图选项")
        }.padding(3).background(Color.primary.opacity(0.03), in: Capsule())
    }

    private var dateNavigation: some View {
        HStack {
            Button { shift(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 13)).frame(width: 30, height: 30) }.accessibilityLabel("上一段日期")
            Spacer()
            Button { jumpDate = nav.selectedDate; showingDatePicker = true } label: { Text(dateTitle).font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary) }.buttonStyle(.plain).accessibilityLabel("跳转日期").accessibilityValue(dateTitle)
            Spacer()
            Button { shift(1) } label: { Image(systemName: "chevron.right").font(.system(size: 13)).frame(width: 30, height: 30) }.accessibilityLabel("下一段日期")
        }.foregroundStyle(Palette.muted)
    }
    private var dateJumpSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                DatePicker("跳转日期", selection: $jumpDate, displayedComponents: .date).datePickerStyle(.graphical).tint(settings.accent)
                    .environment(\.calendar, settings.calendar).environment(\.timeZone, settings.calendar.timeZone).environment(\.locale, Locale(identifier: "zh_CN"))
                Button("回到今天") { jumpDate = settings.calendar.startOfDay(for: .now) }.font(.subheadline).padding(.bottom, 8)
            }.padding(18).pageBackground().navigationTitle("跳转日期").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("取消") { showingDatePicker = false } }
                    ToolbarItem(placement: .topBarTrailing) { Button("完成") { nav.selectedDate = settings.calendar.startOfDay(for: jumpDate); showingDatePicker = false }.fontWeight(.semibold) }
                }
        }.presentationDetents([.height(500), .large])
    }
    private var dateTitle: String {
        guard let first = days.first, let last = days.last else { return "" }
        if days.count == 1 { return settings.calendarText(first, format: "M月d日 EEEE") }
        return settings.calendarText(first, format: "M月d日") + "–" + settings.calendarText(last, format: "M月d日")
    }
    private func shift(_ delta: Int) { nav.changeDate(by: .day, amount: delta * (nav.mode == .day ? 1 : (nav.mode == .multiDay ? nav.visibleDayCount : 7))) }

    private var timeGrid: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack { if settings.showWeekNumbers { Text("W\(settings.calendar.component(.weekOfYear, from: nav.selectedDate))").font(.system(size: 9)) } }.frame(width: 42)
                ForEach(days, id: \.self) { day in
                    let selected = settings.calendar.isDate(day, inSameDayAs: nav.selectedDate)
                    Button { nav.selectedDate = day } label: {
                        VStack(spacing: 3) {
                            Text(settings.calendarText(day, format: "EEEEE")).font(.system(size: 10))
                            Text(settings.calendarText(day, format: "d")).font(.system(size: 13, weight: .semibold)).foregroundStyle(selected ? .white : .primary).frame(width: 25, height: 25).background(selected ? settings.accent : .clear, in: Circle())
                            if settings.showLunar { Text(CalendarEngine.lunarText(for: day, calendar: settings.calendar)).font(.system(size: 10)).lineLimit(1) }
                            if settings.showHolidays {
                                Text(HolidayEngine.holidays(on: day, calendar: settings.calendar).first?.name ?? "").font(.system(size: 9)).foregroundStyle(settings.accent).lineLimit(1).frame(height: 12)
                            }
                        }.frame(maxWidth: .infinity).padding(.bottom, 8).foregroundStyle(Palette.muted)
                    }.buttonStyle(.plain)
                }
            }
            HolidaySummaryView(date: nav.selectedDate).padding(.bottom, settings.showHolidays ? 6 : 0)
            if occurrences.contains(where: { $0.event.isAllDay }) {
                HStack(spacing: 1) {
                    Text("全天").font(.system(size: 9)).foregroundStyle(Palette.muted).frame(width: 42)
                    ForEach(days, id: \.self) { day in
                        VStack(spacing: 2) { ForEach(dayOccurrences(day).filter { $0.event.isAllDay }) { item in Button { nav.presentation = .detail(item.event, item.start) } label: { Text(item.event.title).font(.system(size: 8, weight: .medium)).lineLimit(1).padding(3).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: item.event.colorHex).opacity(0.23), in: RoundedRectangle(cornerRadius: 4)) }.buttonStyle(.plain) } }.frame(maxWidth: .infinity, minHeight: 23, alignment: .top)
                    }
                }.padding(.bottom, 6)
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    GeometryReader { geometry in
                        let width = max(1, (geometry.size.width - 42) / CGFloat(days.count))
                        ZStack(alignment: .topLeading) {
                            ForEach(0..<25, id: \.self) { hour in
                                HStack(spacing: 5) { Text(String(format: "%02d:00", hour)).font(.system(size: 9)).foregroundStyle(Palette.muted).frame(width: 37, alignment: .trailing); Rectangle().fill(Color.primary.opacity(0.05)).frame(height: 0.5) }.offset(y: CGFloat(hour) * 58).id(hour)
                            }
                            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                                Rectangle().fill(Color.primary.opacity(0.05)).frame(width: 0.5, height: 1392).offset(x: 42 + CGFloat(index) * width)
                                Color.clear.frame(width: width - 1, height: 1392).contentShape(Rectangle()).onTapGesture(coordinateSpace: .local) { location in
                                    let minutes = max(0, min(23 * 60 + 45, Int(location.y / 58 * 60 / 15) * 15))
                                    let start = settings.calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
                                    nav.presentation = .event(nil, start)
                                }.offset(x: 42 + CGFloat(index) * width)
                                ForEach(dayOccurrences(day).filter { !$0.event.isAllDay }) { occurrence in
                                    eventBlock(occurrence, day: day, width: width, column: index)
                                }
                            }
                            nowLine(totalWidth: geometry.size.width).allowsHitTesting(false)
                        }.frame(height: 1395, alignment: .topLeading)
                    }.frame(height: 1395).padding(.top, 4)
                }.scrollIndicators(.hidden).onAppear { proxy.scrollTo(8, anchor: .top) }
            }
        }.padding(.horizontal, 12)
    }

    private func eventBlock(_ item: EventOccurrence, day: Date, width: CGFloat, column: Int) -> some View {
        let start = max(day, item.start)
        let nextDay = settings.calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
        let end = min(nextDay, item.end)
        let startMinute = settings.calendar.component(.hour, from: start) * 60 + settings.calendar.component(.minute, from: start)
        let endMinute = end >= nextDay ? 1440 : settings.calendar.component(.hour, from: end) * 60 + settings.calendar.component(.minute, from: end)
        let duration = max(15, endMinute - startMinute)
        let placement = CalendarEngine.lanes(for: dayOccurrences(day).filter { !$0.event.isAllDay })[item.id]
        let lanes = placement?.count ?? 1
        let lane = placement?.index ?? 0
        let w = max(13, (width - 4) / CGFloat(lanes))
        let height = max(28, CGFloat(duration) / 60 * 58 - 2)
        return Button { nav.presentation = .detail(item.event, item.start) } label: {
            VStack(alignment: .leading, spacing: 3) { Text(item.event.title).font(.system(size: days.count > 4 ? 9 : 11, weight: .semibold)).lineLimit(2); Text(settings.timeText(item.start)).font(.system(size: 8)).opacity(0.72); Spacer(minLength: 0) }.padding(.horizontal, 5).padding(.vertical, 7).frame(width: w, height: height, alignment: .topLeading).background(Color(hex: item.event.colorHex).opacity(0.29), in: RoundedRectangle(cornerRadius: 5)).overlay(alignment: .leading) { Capsule().fill(Color(hex: item.event.colorHex)).frame(width: 2).padding(.vertical, 4) }
        }.buttonStyle(.plain)
            .contextMenu {
                Button("编辑", systemImage: "pencil") { nav.presentation = .event(item.event, item.start) }
                Button("延长 15 分钟", systemImage: "arrow.down.to.line") { resize(item, minutes: 15) }
                Button("缩短 15 分钟", systemImage: "arrow.up.to.line") { resize(item, minutes: -15) }
                Button("移至明天", systemImage: "calendar.badge.clock") { requestMove(item, to: settings.calendar.date(byAdding: .day, value: 1, to: item.start) ?? item.start) }
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.35).sequenced(before: DragGesture(minimumDistance: 0)).onEnded { value in
                guard case .second(true, let drag?) = value else { return }
                let dayDelta = Int((drag.translation.width / width).rounded())
                let minuteDelta = Int((drag.translation.height / 58 * 60 / 15).rounded()) * 15
                guard dayDelta != 0 || minuteDelta != 0 else { return }
                let movedDay = settings.calendar.date(byAdding: .day, value: dayDelta, to: item.start) ?? item.start
                let date = settings.calendar.date(byAdding: .minute, value: minuteDelta, to: movedDay) ?? movedDay
                requestMove(item, to: date)
            })
            .overlay(alignment: .bottom) {
                Capsule().fill(Color(hex: item.event.colorHex).opacity(0.75)).frame(width: min(22, max(8, w - 8)), height: 3).frame(width: w, height: 12).contentShape(Rectangle())
                    .highPriorityGesture(DragGesture(minimumDistance: 4).onEnded { value in
                        let delta = Int((value.translation.height / 58 * 60 / 15).rounded()) * 15
                        if delta != 0 { resize(item, minutes: delta) }
                    }).accessibilityElement().accessibilityLabel("调整 \(item.event.title) 时长").accessibilityAdjustableAction { direction in
                        switch direction { case .increment: resize(item, minutes: 15); case .decrement: resize(item, minutes: -15); @unknown default: break }
                    }
            }
            .offset(x: 44 + CGFloat(column) * width + CGFloat(lane) * w, y: CGFloat(startMinute) / 60 * 58)
    }

    @ViewBuilder private func nowLine(totalWidth: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            if let index = days.firstIndex(where: { settings.calendar.isDate($0, inSameDayAs: timeline.date) }) {
                let minute = settings.calendar.component(.hour, from: timeline.date) * 60 + settings.calendar.component(.minute, from: timeline.date)
                let width = (totalWidth - 42) / CGFloat(days.count)
                HStack(spacing: 0) { Circle().fill(settings.accent).frame(width: 5, height: 5); Rectangle().fill(settings.accent.opacity(0.8)).frame(height: 1) }.frame(width: width).offset(x: 40 + CGFloat(index) * width, y: CGFloat(minute) / 60 * 58)
            }
        }
    }

    private var agendaList: some View {
        ScrollView {
            VStack(spacing: 18) {
                ForEach(days, id: \.self) { day in
                    let items = dayOccurrences(day)
                    let dayTasks = tasks.filter { $0.deletedAt == nil && $0.status != "abandoned" && (nav.showCompleted || !$0.isCompleted) && $0.parentID == nil && $0.dueAt.map { settings.calendar.isDate($0, inSameDayAs: day) } == true }
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(title: settings.calendarText(day, format: "M月d日 EEEE"), detail: settings.calendar.isDateInToday(day) ? "今天" : nil)
                        if settings.showLunar { Text("农历" + CalendarEngine.lunarText(for: day, calendar: settings.calendar, fullDate: true)).font(.caption).foregroundStyle(Palette.muted) }
                        HolidaySummaryView(date: day)
                        if items.isEmpty && (nav.mode != .timeline || dayTasks.isEmpty) { Text("没有安排，享受自由时光").font(.footnote).foregroundStyle(Palette.muted).padding(.vertical, 12) }
                        ForEach(items) { item in AgendaEventCard(occurrence: item, timeFormat: settings.use24Hour, settings: settings) { nav.presentation = .detail(item.event, item.start) } }
                        if nav.mode == .timeline {
                            ForEach(dayTasks) { task in Button { nav.presentation = .task(task) } label: { Label(task.title, systemImage: task.isCompleted ? "checkmark.circle.fill" : "circle").font(.system(size: 13)).foregroundStyle(task.isCompleted ? Palette.muted : .primary).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Palette.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 12)) }.buttonStyle(.plain) }
                            ForEach(habitEntries.filter { settings.calendar.isDate($0.date, inSameDayAs: day) }) { entry in if let habit = habits.first(where: { $0.id == entry.habitID }) { Label("\(habit.title) · \(entry.value.formatted()) \(habit.unit)", systemImage: habit.symbol).font(.system(size: 12)).foregroundStyle(Color(hex: habit.colorHex)) } }
                        }
                    }.appCard()
                }
            }.padding(18)
        }.scrollIndicators(.hidden)
    }
    private func dayOccurrences(_ date: Date) -> [EventOccurrence] { let end = settings.calendar.date(byAdding: .day, value: 1, to: date) ?? date; return occurrences.filter { $0.start < end && $0.end > date } }
    private func requestMove(_ item: EventOccurrence, to date: Date) {
        guard item.event.deletedAt == nil, item.event.status != "cancelled" else { return }
        moveTarget = item; pendingMove = date
        if item.event.recurrence == "none" { confirmMove(single: false) }
        else { showMoveOptions = true }
    }
    private func confirmMove(single: Bool) {
        guard let item = moveTarget, let date = pendingMove else { return }
        defer { moveTarget = nil; pendingMove = nil; showMoveOptions = false }
        guard item.event.deletedAt == nil, item.event.status != "cancelled" else { return }
        if single && item.event.recurrence != "none" {
            if !item.event.excludedDates.contains(item.start) { item.event.excludedDates.append(item.start) }
            item.event.updatedAt = .now
            let copy = DataStore.duplicate(event: item.event, on: date, context: context)
            copy.startAt = date; copy.endAt = date.addingTimeInterval(item.end.timeIntervalSince(item.start)); copy.seriesID = item.event.id
        } else {
            do { try CalendarEngine.moveSeries(item.event, occurrenceStart: item.start, to: date, events: context.fetch(FetchDescriptor<CalendarEvent>())) }
            catch { context.rollback(); nav.alert = error.localizedDescription; return }
        }
        persistTimelineChange()
    }
    private func resize(_ item: EventOccurrence, minutes: Int) {
        guard item.event.deletedAt == nil, item.event.status != "cancelled", minutes != 0, item.end.addingTimeInterval(Double(minutes) * 60) > item.start else { return }
        resizeTarget = item; pendingResizeMinutes = minutes
        if item.event.recurrence == "none" { confirmResize(single: false) }
        else { showResizeOptions = true }
    }
    private func confirmResize(single: Bool) {
        guard let item = resizeTarget else { return }
        defer { resizeTarget = nil; pendingResizeMinutes = 0; showResizeOptions = false }
        let delta = Double(pendingResizeMinutes) * 60
        guard item.event.deletedAt == nil, item.event.status != "cancelled", item.end.addingTimeInterval(delta) > item.start, item.event.endAt.addingTimeInterval(delta) > item.event.startAt else { return }
        if single {
            if !item.event.excludedDates.contains(item.start) { item.event.excludedDates.append(item.start) }; item.event.updatedAt = .now
            let copy = DataStore.duplicate(event: item.event, on: item.start, context: context)
            copy.startAt = item.start; copy.endAt = item.end.addingTimeInterval(delta); copy.seriesID = item.event.id
        } else { item.event.endAt = item.event.endAt.addingTimeInterval(delta); item.event.updatedAt = .now }
        persistTimelineChange()
    }
    private func persistTimelineChange() {
        do { try context.save(); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) } }
        catch { context.rollback(); nav.alert = error.localizedDescription }
    }
}

private extension Optional where Wrapped == UUID {
    func map(_ predicate: (UUID) -> Bool, default fallback: Bool) -> Bool { self.map(predicate) ?? fallback }
}

struct YearCalendarView: View {
    let events: [CalendarEvent]
    @Environment(CalendarNavigation.self) private var nav
    @EnvironmentObject private var settings: AppSettings
    @Query private var calendars: [CalendarFolder]
    @Query private var importantDates: [ImportantDate]
    private struct DayActivity {
        var count = 0
        var colorHex = "3978FF"
        var importantColorHex: String?
    }
    private var yearActivity: [Date: DayActivity] {
        let calendar = settings.calendar
        guard let interval = calendar.dateInterval(of: .year, for: nav.selectedDate) else { return [:] }
        let hidden = Set(calendars.filter { !$0.isVisible }.map(\.id))
        let visible = events.filter { event in
            event.deletedAt == nil && event.status != "cancelled" && !(event.calendarID.map(hidden.contains) ?? false) &&
            (nav.selectedCalendarID == nil || event.calendarID == nav.selectedCalendarID) &&
            (nav.selectedCategory == "全部" || event.category == nav.selectedCategory) &&
            (nav.showCompleted || event.status != "completed")
        }
        // Expand once for the selected year, then bucket cross-day occurrences
        // with an exclusive end. Miniature date cells only read this dictionary.
        let occurrences = CalendarEngine.occurrences(events: visible, from: interval.start, to: interval.end, calendar: calendar)
        var result: [Date: DayActivity] = [:]
        for item in occurrences {
            var day = calendar.startOfDay(for: max(interval.start, item.start))
            let end = min(interval.end, item.end)
            while day < end {
                var activity = result[day] ?? DayActivity()
                activity.count += 1
                if activity.count == 1 { activity.colorHex = item.event.colorHex }
                result[day] = activity
                guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
                day = next
            }
        }
        for item in importantDates {
            let target = ImportantDateMath.nextDate(for: item.date, yearly: item.repeatsYearly, now: interval.start, calendar: calendar)
            guard target >= interval.start, target < interval.end else { continue }
            let day = calendar.startOfDay(for: target)
            var activity = result[day] ?? DayActivity()
            activity.importantColorHex = item.colorHex
            result[day] = activity
        }
        return result
    }
    var body: some View {
        let activity = yearActivity
        return ScrollView {
            VStack(spacing: 16) {
                PageHeader(title: settings.calendarText(nav.selectedDate, format: "yyyy年")) { HStack { Button { nav.changeDate(by: .year, amount: -1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("上一年"); Button("今天") { nav.selectedDate = settings.calendar.startOfDay(for: .now) }; Button { nav.changeDate(by: .year, amount: 1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("下一年") } }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(1...12, id: \.self) { month in miniMonth(month, activity: activity) }
                }.padding(.horizontal, 18)
                Button("返回周视图") { nav.mode = .week }.font(.footnote).padding()
            }
        }.scrollIndicators(.hidden)
    }
    private func miniMonth(_ month: Int, activity: [Date: DayActivity]) -> some View {
        let start = settings.calendar.date(from: DateComponents(year: settings.calendar.component(.year, from: nav.selectedDate), month: month, day: 1)) ?? nav.selectedDate
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(month)月").font(.system(size: 14, weight: .semibold)).foregroundStyle(settings.accent)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(Array(CalendarEngine.monthDays(containing: start, calendar: settings.calendar).enumerated()), id: \.offset) { _, date in
                    let sameMonth = settings.calendar.component(.month, from: date) == month
                    let today = settings.calendar.isDateInToday(date)
                    let marker = sameMonth ? activity[settings.calendar.startOfDay(for: date)] : nil
                    let count = marker?.count ?? 0
                    Button { nav.selectedDate = date; nav.mode = .day } label: {
                        Text(settings.calendarText(date, format: "d")).font(.system(size: 8, weight: .medium)).foregroundStyle(today ? .white : sameMonth ? .primary : Palette.muted.opacity(0.25)).frame(width: 18, height: 18)
                            .background(today ? settings.accent : count > 0 ? Color(hex: marker?.colorHex ?? "3978FF").opacity(min(0.32, 0.07 + Double(count) * 0.05)) : .clear, in: Circle())
                            .overlay(alignment: .bottom) {
                                if let color = marker?.importantColorHex { Image(systemName: "gift.fill").font(.system(size: 5)).foregroundStyle(Color(hex: color)).offset(y: 1) }
                                else if count > 0 { Circle().fill(today ? .white : Color(hex: marker?.colorHex ?? "3978FF")).frame(width: 2, height: 2).offset(y: -1) }
                            }
                    }.buttonStyle(.plain).accessibilityLabel(settings.calendarText(date, format: "M月d日") + (count > 0 ? "，\(count) 项日程" : "") + (marker?.importantColorHex != nil ? "，重要日期" : ""))
                }
            }
        }.appCard(padding: 13)
    }
}
