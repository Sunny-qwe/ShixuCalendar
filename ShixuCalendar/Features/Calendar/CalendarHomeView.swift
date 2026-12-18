import SwiftUI
import SwiftData

struct CalendarHomeView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @State private var nav = CalendarNavigation()
    @State private var seedError: String?
    @State private var creatingTask = false
    @State private var draftText = ""
    @Query(sort: \CalendarEvent.startAt) private var storedEvents: [CalendarEvent]
    @Query private var folders: [CalendarFolder]
    @Query private var tasks: [TodoItem]
    @Query private var importantDates: [ImportantDate]
    @State private var firstLaunchInfo = false
    @State private var routedNotification = false
    @State private var jumpingToDate = false
    @State private var gridWidth: CGFloat = 0
    @State private var rangeStart: Date?
    @State private var rangeEnd: Date?
    @State private var suppressMonthSwipeUntil = Date.distantPast
    @State private var keyboardIsVisible = false
    @Environment(\.scenePhase) private var scenePhase

    private var events: [CalendarEvent] { storedEvents.filter { event in event.deletedAt == nil && !(folders.first { $0.id == event.calendarID }.map { !$0.isVisible } ?? false) } }
    private var selectedEvents: [EventOccurrence] {
        CalendarEngine.occurrences(events: events.filter { event in
            (nav.selectedCalendarID == nil || event.calendarID == nav.selectedCalendarID) &&
            (nav.selectedCategory == "全部" || event.category == nav.selectedCategory) &&
            (event.status != "completed" || nav.showCompleted)
        }, from: nav.selectedDate, to: settings.calendar.date(byAdding: .day, value: 1, to: nav.selectedDate) ?? nav.selectedDate.addingTimeInterval(86400), calendar: settings.calendar)
    }

    var body: some View {
        NavigationStack {
            tabContent.frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { AppBackground() }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !keyboardIsVisible { bottomBar }
                }
                .toolbar(.hidden, for: .navigationBar)
                .sheet(item: $nav.presentation, onDismiss: { nav.pendingDueDate = nil; WidgetBridge.update(context: context) }) { destination in sheet(for: destination) }
                .sheet(isPresented: $creatingTask) { quickTaskSheet }
                .sheet(isPresented: $jumpingToDate) { dateJumpSheet }
                .alert("操作没有完成", isPresented: Binding(get: { nav.alert != nil }, set: { if !$0 { nav.alert = nil } })) { Button("好", role: .cancel) { nav.alert = nil } } message: { Text(nav.alert ?? "请重试。") }
                .alert("数据尚未初始化", isPresented: Binding(get: { seedError != nil }, set: { if !$0 { seedError = nil } })) { Button("重试") { seed() }; Button("好", role: .cancel) { } } message: { Text(seedError ?? "") }
                .task { seed(); if let info = NotificationService.shared.takePendingOpenInfo() { routeNotice(info) } else if !routedNotification && !UserDefaults.standard.bool(forKey: "intro.shown") { firstLaunchInfo = true }; reconcileFocus() }
                .sheet(isPresented: $firstLaunchInfo) { WelcomeView { UserDefaults.standard.set(true, forKey: "intro.shown"); firstLaunchInfo = false } }
                .onChange(of: scenePhase) { _, phase in if phase == .active { reconcileFocus(); Task { await NotificationService.shared.reschedule(context: context) }; WidgetBridge.update(context: context) } }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("ShixuOpenEntity"))) { notice in if let info = NotificationService.shared.takePendingOpenInfo() ?? notice.userInfo { firstLaunchInfo = false; routeNotice(info) } }
                .onOpenURL { url in
                    if url.scheme == "shixu" { nav.tab = .calendar; nav.selectedDate = settings.calendar.startOfDay(for: .now) }
                    else if url.pathExtension.lowercased() == "ics" { nav.presentation = .openICS(url) }
                    else if url.host?.contains("icloud.com") == true {
                        guard BuildCapabilities.cloudKit else {
                            nav.alert = "当前安装包使用本机日历，iCloud 共享需要配置开发者账户与云容器。"
                            return
                        }
                        Task { do { try await SharingService.shared.acceptShareURL(url); nav.tab = .profile; nav.profileDestination = .sharing } catch { nav.alert = error.localizedDescription } }
                    }
                }
                .onChange(of: nav.selectedDate) { _, _ in WidgetBridge.update(context: context) }
                .onChange(of: settings.timeZoneID) { _, _ in nav.selectedDate = settings.calendar.startOfDay(for: nav.selectedDate); Task { await NotificationService.shared.reschedule(context: context) }; WidgetBridge.update(context: context) }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in nav.selectedDate = settings.calendar.startOfDay(for: .now); Task { await NotificationService.shared.reschedule(context: context) }; WidgetBridge.update(context: context) }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardIsVisible = true }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardIsVisible = false }
        }
        .tint(settings.accent)
        .environment(nav)
    }

    @ViewBuilder private var tabContent: some View {
        switch nav.tab {
        case .calendar: calendarPage
        case .tasks: TasksView()
        case .views: alternatePage
        case .profile: ProfileView()
        }
    }

    private var calendarPage: some View {
        ScrollView {
            VStack(spacing: 14) {
                PageHeader(title: "日历", subtitle: "规划时间 · 更好生活") {
                    HStack(spacing: 18) {
                        Button { nav.presentation = .search } label: { Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .regular)).foregroundStyle(.primary) }.accessibilityLabel("搜索日程")
                        AddButton { addMenu() }
                    }
                }
                .confirmationDialog("快速创建", isPresented: $nav.showCreateMenu, titleVisibility: .visible) {
                    Button("新建日程") { nav.presentation = .event(nil, nav.selectedDate) }
                    Button("新建待办") { nav.pendingDueDate = nav.selectedDate; nav.presentation = .task(nil) }
                    Button("记录习惯") { nav.tab = .profile; nav.profileDestination = .habits }
                    Button("添加重要日期") { nav.tab = .profile; nav.profileDestination = .importantDates }
                }
                monthCard.padding(.horizontal, 18)
                todayAgenda.padding(.horizontal, 18)
            }.padding(.bottom, 15)
        }.scrollIndicators(.hidden)
    }

    private var monthCard: some View {
        let dates = CalendarEngine.monthDays(containing: nav.selectedDate, calendar: settings.calendar)
        let information = monthInformation(dates)
        return VStack(spacing: 14) {
            HStack {
                Menu {
                    Button("跳转到日期", systemImage: "calendar") { jumpingToDate = true }
                    Button("回到今天", systemImage: "arrow.uturn.backward") { nav.selectedDate = settings.calendar.startOfDay(for: .now) }
                    Toggle("显示农历", isOn: $settings.showLunar)
                    Toggle("显示节日", isOn: $settings.showHolidays)
                    Button("上一年", systemImage: "chevron.left.2") { nav.changeDate(by: .year, amount: -1) }
                    ForEach(Array(CalendarViewMode.allCases), id: \.id) { mode in Button(mode.rawValue + "视图") { nav.mode = mode; nav.tab = mode == .month ? .calendar : .views } }
                } label: { HStack(spacing: 6) { Text(settings.calendarText(nav.selectedDate, format: "yyyy年M月")).font(.system(size: 18, weight: .bold)); Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)) }.foregroundStyle(.primary) }
                Spacer()
                if !settings.calendar.isDateInToday(nav.selectedDate) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            nav.selectedDate = settings.calendar.startOfDay(for: .now)
                        }
                    } label: {
                        Text("今")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(settings.accent)
                            .frame(width: 24, height: 24)
                            .background(settings.accent.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("回到今天")
                }
                WeatherBadgeView().scaleEffect(0.86, anchor: .trailing).frame(maxWidth: 90)
                Button { nav.changeDate(by: .month, amount: -1) } label: { Image(systemName: "chevron.left").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted).frame(width: 27, height: 30) }.accessibilityLabel("上个月").accessibilityIdentifier("calendar.previousMonth")
                Button { nav.changeDate(by: .month, amount: 1) } label: { Image(systemName: "chevron.right").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted).frame(width: 27, height: 30) }.accessibilityLabel("下个月").accessibilityIdentifier("calendar.nextMonth")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 5) {
                ForEach(weekdaySymbols, id: \.self) { day in Text(day).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted).frame(maxWidth: .infinity).frame(height: 21) }
                ForEach(Array(dates.enumerated()), id: \.offset) { _, day in dateCell(day, info: information[day] ?? MonthDayInformation()) }
            }
            .coordinateSpace(name: "monthGrid")
            .background { GeometryReader { geometry in Color.clear.preference(key: MonthGridWidthKey.self, value: geometry.size.width) } }
            .onPreferenceChange(MonthGridWidthKey.self) { gridWidth = $0 }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.4).sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("monthGrid"))).onChanged { value in
                if case .second(true, let drag?) = value {
                    suppressMonthSwipeUntil = Date().addingTimeInterval(1)
                    rangeStart = dateAtGridLocation(drag.startLocation, dates: dates)
                    rangeEnd = dateAtGridLocation(drag.location, dates: dates)
                }
            }.onEnded { value in
                defer { rangeStart = nil; rangeEnd = nil }
                guard case .second(true, let drag?) = value, let first = dateAtGridLocation(drag.startLocation, dates: dates), let last = dateAtGridLocation(drag.location, dates: dates) else { return }
                nav.selectedDate = first
                if first == last { nav.presentation = .event(nil, first) }
                else { nav.presentation = .eventRange(min(first, last), max(first, last)) }
            })
        }
        .contentShape(Rectangle())
        // Swipe left/right across the calendar card to switch month, alongside
        // (not instead of) day taps, vertical scrolling and long-press range
        // selection: only a clearly horizontal drag counts.
        .simultaneousGesture(DragGesture(minimumDistance: 10).onEnded { value in
            guard Date() > suppressMonthSwipeUntil, rangeStart == nil,
                  let amount = Self.monthSwipeAmount(translation: value.translation,
                                                     predictedEndTranslation: value.predictedEndTranslation) else { return }
            withAnimation(.easeInOut(duration: 0.22)) {
                nav.changeDate(by: .month, amount: amount)
            }
        })
        .appCard(padding: 14)
    }

    /// A short drag or a quick horizontal flick switches month; mostly
    /// vertical movement stays with page scrolling.
    static func monthSwipeAmount(translation: CGSize, predictedEndTranslation: CGSize) -> Int? {
        let dx = translation.width, dy = translation.height
        let predicted = predictedEndTranslation
        let dragged = abs(dx) > 32 && abs(dx) > abs(dy) * 1.4
        let flicked = abs(predicted.width) > 90
            && abs(predicted.width) > abs(predicted.height) * 1.5
            && (predicted.width < 0) == (dx < 0)
        guard dragged || flicked else { return nil }
        return dx < 0 ? 1 : -1
    }

    private func dateCell(_ date: Date, info: MonthDayInformation) -> some View {
        let day = settings.calendar.component(.day, from: date)
        let outside = settings.calendar.component(.month, from: date) != settings.calendar.component(.month, from: nav.selectedDate)
        let isToday = settings.calendar.isDateInToday(date)
        let isSelected = settings.calendar.isDate(date, inSameDayAs: nav.selectedDate)
        let selectedRange = rangeStart.flatMap { first in rangeEnd.map { date >= min(first, $0) && date <= max(first, $0) } } ?? false
        let lunar = CalendarEngine.lunarText(for: date, calendar: settings.calendar)
        let primarySubtitle: (text: String, accent: Bool)? = {
            if settings.showHolidays, let holiday = info.holidays.first {
                let suffix = info.holidays.count > 1 ? "+\(info.holidays.count - 1)" : ""
                return (holiday.name + suffix, true)
            }
            if settings.showLunar, let term = info.solarTerm {
                return (term, true)
            }
            if settings.showLunar {
                return (lunar, false)
            }
            return nil
        }()
        var accessibilityParts = [settings.calendarText(date, format: "M月d日EEEE")]
        if settings.showLunar {
            var lunarPart = "农历" + CalendarEngine.lunarText(for: date, calendar: settings.calendar, fullDate: true)
            if let term = info.solarTerm { lunarPart += "，\(term)" }
            accessibilityParts.append(lunarPart)
        }
        if settings.showHolidays {
            accessibilityParts.append("\(info.holidays.count) 项节日")
            if let holiday = info.holidays.first { accessibilityParts.append(holiday.name) }
        }
        if let kind = info.statutory { accessibilityParts.append(kind.label) }
        accessibilityParts.append("\(info.events) 个日程，\(info.tasks) 个待办")
        if info.conflict { accessibilityParts.append("存在时间冲突") }
        return Button { nav.selectedDate = settings.calendar.startOfDay(for: date) } label: {
            VStack(spacing: 2) {
                Text("\(day)").font(.system(size: 13, weight: isToday || isSelected ? .semibold : .regular))
                    .foregroundStyle(isToday ? .white : isSelected ? settings.accent : outside ? Palette.muted.opacity(0.48) : settings.calendar.isDateInWeekend(date) ? Palette.danger : Color.primary)
                    .frame(width: 29, height: 29).background(isToday ? settings.accent : isSelected ? settings.accent.opacity(0.12) : .clear, in: Circle())
                    .overlay { if isSelected && !isToday { Circle().stroke(settings.accent.opacity(0.45), lineWidth: 0.8).frame(width: 29, height: 29) } }
                if settings.showLunar || settings.showHolidays {
                    Text(primarySubtitle?.text ?? "")
                        .font(.system(size: 9.5, weight: primarySubtitle?.accent == true ? .medium : .regular))
                        .foregroundStyle(primarySubtitle?.accent == true ? settings.accent.opacity(outside ? 0.45 : 1) : Palette.muted.opacity(outside ? 0.5 : 1))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(height: 13)
                }
                HStack(spacing: 2) {
                    ForEach(Array(info.colors.prefix(3).enumerated()), id: \.offset) { _, color in Circle().fill(Color(hex: color)).frame(width: 3.5, height: 3.5) }
                    if info.tasks > 0 { Text("\(info.tasks)").font(.system(size: 6, weight: .bold)).foregroundStyle(settings.accent) }
                    if info.important { Image(systemName: "gift.fill").font(.system(size: 6)).foregroundStyle(Palette.pink) }
                    if info.conflict { Image(systemName: "exclamationmark").font(.system(size: 6, weight: .bold)).foregroundStyle(Palette.danger) }
                }
                    .frame(height: 5)
            }.frame(maxWidth: .infinity).frame(height: monthDayHeight).background(selectedRange ? settings.accent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(alignment: .topTrailing) {
                if let kind = info.statutory {
                    Text(kind.badge).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 15, height: 15)
                        .background(kind == .rest ? Palette.danger : Palette.muted, in: RoundedRectangle(cornerRadius: 4))
                        .opacity(outside ? 0.45 : 1).padding(.top, 1).padding(.trailing, 2)
                }
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(accessibilityParts.joined(separator: "，"))
            .accessibilityIdentifier("calendar.day." + settings.calendarText(date, format: "yyyy-MM-dd"))
            .accessibilityAction(named: "新建日程") { nav.presentation = .event(nil, date) }
            .accessibilityAction(named: "新建待办") { nav.pendingDueDate = date; nav.presentation = .task(nil) }
    }

    private var todayAgenda: some View {
        VStack(spacing: 11) {
            if settings.showLunar {
                let term = HolidayEngine.solarTerm(on: nav.selectedDate, calendar: settings.calendar)
                let lunarLine = "农历" + CalendarEngine.lunarText(for: nav.selectedDate, calendar: settings.calendar, fullDate: true) + (term.map { " · \($0)" } ?? "")
                Text(lunarLine)
                    .font(.system(size: 12)).foregroundStyle(Palette.muted).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("calendar.lunarDate")
            }
            HolidaySummaryView(date: nav.selectedDate)
            HStack {
                VStack(alignment: .leading, spacing: 3) { Button { nav.selectedDate = settings.calendar.startOfDay(for: .now) } label: { Text((settings.calendar.isDateInToday(nav.selectedDate) ? "今日 · " : "") + settings.calendarText(nav.selectedDate, format: "M月d日 EEEE")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary) }; Text("\(selectedEvents.count) 个安排 · 轻松掌握每个重要时刻").font(.system(size: 11)).foregroundStyle(Palette.muted) }
                Spacer()
                Menu {
                    ForEach(["全部", "工作", "学习", "生活", "运动", "重要"], id: \.self) { category in Button { nav.selectedCategory = category } label: { if category == nav.selectedCategory { Label(category, systemImage: "checkmark") } else { Text(category) } } }
                    Divider()
                    Button { nav.mode = .agenda; nav.tab = .views } label: { Label("查看全部日程", systemImage: "list.bullet") }
                } label: { Image(systemName: "slider.horizontal.3").font(.system(size: 15)).foregroundStyle(Palette.muted).frame(width: 34, height: 34).background(Color(hex: "F4F5FB"), in: Circle()) }
            }
            if let error = nav.fetchError { ErrorBanner(message: error) }
            if selectedEvents.isEmpty { EmptyState(symbol: "sun.max", title: "这一天还没有安排", message: "慢一点也很好，准备好时添加一个日程。").padding(.vertical, 2) }
            else {
                ForEach(selectedEvents) { occurrence in AgendaEventCard(occurrence: occurrence, timeFormat: settings.use24Hour, settings: settings) { nav.presentation = .detail(occurrence.event, occurrence.start) } }
            }
        }.padding(.horizontal, 2)
    }

    private var focusPrompt: some View {
        HStack(spacing: 12) { Image(systemName: "timer").font(.system(size: 17, weight: .medium)).foregroundStyle(.white).frame(width: 38, height: 38).background(Palette.purple.gradient, in: RoundedRectangle(cornerRadius: 13)); VStack(alignment: .leading, spacing: 3) { Text("给今天一点专注时间").font(.system(size: 13, weight: .semibold)); Text("开始一段番茄钟 · 默认 25 分钟").font(.system(size: 11)).foregroundStyle(Palette.muted) }; Spacer(); Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted) }.appCard(padding: 14)
    }

    private var alternatePage: some View {
        Group {
            switch nav.mode {
            case .month: calendarPage
            case .day, .week, .multiDay, .agenda, .timeline: CalendarTimelineView(events: events)
            case .year: YearCalendarView(events: events)
            }
        }
    }

    private var bottomBar: some View {
        FloatingTabBar(selection: Binding(get: { nav.tab }, set: { tab in
            nav.tab = tab
            if tab == .views && nav.mode == .month { nav.mode = .week }
        }))
    }

    @ViewBuilder private func sheet(for destination: SheetDestination) -> some View {
        switch destination {
        case .event(let event, let date): EventComposerView(event: event, startDate: date)
        case .eventRange(let start, let end): EventComposerView(startDate: start, rangeEnd: end)
        case .task(let task): TaskEditorView(task: task, initialDate: nav.pendingDueDate)
        case .search: SearchView(events: events)
        case .notifications: NavigationStack { NotificationCenterView().toolbar { ToolbarItem(placement: .topBarLeading) { Button("完成") { nav.presentation = nil } } } }
        case .calendars: NavigationStack { CalendarManagementView().toolbar { ToolbarItem(placement: .topBarLeading) { Button("完成") { nav.presentation = nil } } } }
        case .focus: NavigationStack { FocusHubView().toolbar { ToolbarItem(placement: .topBarLeading) { Button("完成") { nav.presentation = nil } } } }
        case .settings: NavigationStack { SettingsView() }
        case .detail(let event, let date): EventDetailView(event: event, occurrenceStart: date)
        case .importICS: ICSImportView()
        case .openICS(let url): ICSImportView(sourceURL: url)
        }
    }

    private var quickTaskSheet: some View {
        NavigationStack { Form { TextField("写下一个待办……", text: $draftText).submitLabel(.done).onSubmit(quickSaveTask); DatePicker("截止日期", selection: $nav.selectedDate, displayedComponents: [.date, .hourAndMinute]); Picker("优先级", selection: $nav.quickTaskPriority) { Text("低").tag(0); Text("普通").tag(1); Text("高").tag(2); Text("紧急").tag(3) } }.navigationTitle("快速新建待办").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { creatingTask = false } }; ToolbarItem(placement: .confirmationAction) { Button("保存", action: quickSaveTask).disabled(draftText.trimmed.isEmpty) } } }
            .presentationDetents([.medium]).presentationDragIndicator(.visible)
    }

    private func addMenu() { nav.showCreateMenu = true }
    private var weekdaySymbols: [String] { let all = settings.calendar.veryShortWeekdaySymbols; let offset = settings.calendar.firstWeekday - 1; return Array(all[offset...] + all[..<offset]) }
    private func reconcileFocus() { do { try FocusTimerState.shared.reconcile(context: context) } catch { nav.alert = "记录专注时间失败：\(error.localizedDescription)" } }
    private func routeNotice(_ info: [AnyHashable: Any]) {
        routedNotification = true
        let entity = info["entity"] as? String
        if entity == "focus" || entity == "habit" || entity == "importantDate" || entity == "goal" || entity == "milestone" {
            nav.presentation = nil; nav.tab = .profile
            if entity == "focus" { nav.profileDestination = .focus }
            else if entity == "habit" { nav.profileDestination = .habits }
            else if entity == "importantDate" { nav.profileDestination = .importantDates }
            else { nav.profileDestination = .goals }
            return
        }
        if entity == "holiday" {
            nav.presentation = nil; nav.profileDestination = nil; nav.tab = .calendar
            if let timestamp = info["date"] as? TimeInterval {
                nav.selectedDate = settings.calendar.startOfDay(for: Date(timeIntervalSince1970: timestamp))
            } else {
                nav.selectedDate = settings.calendar.startOfDay(for: .now)
            }
            return
        }
        if entity == "overdue" {
            nav.presentation = nil; nav.profileDestination = nil; nav.tab = .tasks
            return
        }
        if entity == "morningBriefing" {
            nav.presentation = nil; nav.profileDestination = nil; nav.tab = .calendar
            nav.selectedDate = settings.calendar.startOfDay(for: .now)
            return
        }
        if entity == "summary" {
            nav.presentation = nil; nav.profileDestination = nil; nav.tab = .calendar
            let today = settings.calendar.startOfDay(for: .now)
            nav.selectedDate = settings.calendar.date(byAdding: .day, value: 1, to: today) ?? today
            return
        }
        guard let rawID = info["id"] as? String, let id = UUID(uuidString: rawID) else { nav.presentation = .notifications; return }
        if entity == "task", let task = tasks.first(where: { $0.id == id && $0.deletedAt == nil && $0.status != "cancelled" }) { nav.presentation = .task(task) }
        else if let event = storedEvents.first(where: { $0.id == id && $0.deletedAt == nil }) { let timestamp = info["occurrence"] as? TimeInterval; nav.presentation = .detail(event, timestamp.map { Date(timeIntervalSince1970: $0) } ?? event.startAt) }
        else { nav.presentation = .notifications }
    }
    private func quickSaveTask() {
        guard !draftText.trimmed.isEmpty else { return }
        do { let item = TodoItem(title: draftText.trimmed, dueAt: nav.selectedDate, priority: nav.quickTaskPriority); context.insert(item); try DataStore.save(context: context); Task { await NotificationService.shared.scheduleTask(item, requestPermissionIfNeeded: true) }; draftText = ""; creatingTask = false; nav.alert = nil; WidgetBridge.update(context: context) } catch { nav.alert = "保存待办失败：\(error.localizedDescription)" }
    }
    private func seed() { do { try DataStore.seedIfNeeded(context: context); seedError = nil; WidgetBridge.update(context: context) } catch { seedError = error.localizedDescription } }
    private var dateJumpSheet: some View {
        NavigationStack { DatePicker("跳转日期", selection: $nav.selectedDate, displayedComponents: .date).datePickerStyle(.graphical).environment(\.timeZone, settings.calendar.timeZone).padding(20).navigationTitle("跳转日期").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { nav.selectedDate = settings.calendar.startOfDay(for: nav.selectedDate); jumpingToDate = false } } } }.presentationDetents([.medium, .large])
    }
    private var monthDayHeight: CGFloat { 39 + ((settings.showLunar || settings.showHolidays) ? 15 : 0) }
    private func dateAtGridLocation(_ point: CGPoint, dates: [Date]) -> Date? {
        let rowHeight = monthDayHeight + 5
        guard gridWidth > 0, point.x >= 0, point.x < gridWidth, point.y >= 26 else { return nil }
        guard (point.y - 26).truncatingRemainder(dividingBy: rowHeight) < monthDayHeight else { return nil }
        let column = min(6, Int(point.x / (gridWidth / 7)))
        let index = Int((point.y - 26) / rowHeight) * 7 + column
        return dates.indices.contains(index) ? dates[index] : nil
    }
    private func monthInformation(_ dates: [Date]) -> [Date: MonthDayInformation] {
        guard let first = dates.first, let last = dates.last, let end = settings.calendar.date(byAdding: .day, value: 1, to: last) else { return [:] }
        let items = CalendarEngine.occurrences(events: events, from: first, to: end, calendar: settings.calendar)
        var result: [Date: MonthDayInformation] = [:]
        for day in dates {
            let next = settings.calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
            let daily = items.filter { $0.start < next && $0.end > day }
            let timed = daily.filter { !$0.event.isAllDay && $0.event.availability != "空闲" }.sorted { $0.start < $1.start }
            var latestEnd = Date.distantPast; var conflict = false
            for item in timed { if item.start < latestEnd { conflict = true }; latestEnd = max(latestEnd, item.end) }
            let count = tasks.filter { $0.deletedAt == nil && $0.parentID == nil && !$0.isCompleted && $0.status != "cancelled" && $0.dueAt.map { settings.calendar.isDate($0, inSameDayAs: day) } == true }.count
            let special = importantDates.contains { item in settings.calendar.isDate(ImportantDateMath.nextDate(for: item.date, yearly: item.repeatsYearly, isLunar: item.isLunar, now: day, calendar: settings.calendar), inSameDayAs: day) }
            result[day] = MonthDayInformation(events: daily.count, colors: Array(daily.prefix(3).map(\.event.colorHex)), tasks: count, important: special, conflict: conflict, holidays: settings.showHolidays ? HolidayEngine.holidays(on: day, calendar: settings.calendar) : [], solarTerm: settings.showLunar ? HolidayEngine.solarTerm(on: day, calendar: settings.calendar) : nil, statutory: HolidayEngine.statutoryKind(on: day, calendar: settings.calendar))
        }
        return result
    }
}

private struct MonthDayInformation { var events = 0; var colors: [String] = []; var tasks = 0; var important = false; var conflict = false; var holidays: [CalendarHoliday] = []; var solarTerm: String? = nil; var statutory: StatutoryDayKind? = nil }
private struct MonthGridWidthKey: PreferenceKey { static var defaultValue: CGFloat = 0; static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() } }

struct AgendaEventCard: View {
    let occurrence: EventOccurrence
    let timeFormat: Bool
    @ObservedObject var settings: AppSettings
    var open: () -> Void
    var body: some View {
        let event = occurrence.event
        Button(action: open) {
            HStack(spacing: 10) {
                Capsule().fill(Color(hex: event.colorHex)).frame(width: 3)
                Circle().fill(Color(hex: event.colorHex).opacity(0.9)).frame(width: 9, height: 9).frame(maxHeight: .infinity, alignment: .top).padding(.top, 5)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) { Text(event.isAllDay ? "全天" : settings.timeText(occurrence.start) + " – " + settings.timeText(occurrence.end)).font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.muted); Spacer(); if event.recurrence != "none" { Image(systemName: "repeat").font(.system(size: 9)).foregroundStyle(Palette.muted) } }
                    HStack(alignment: .center) { Text(event.title).font(.system(size: 15, weight: .semibold)).lineLimit(1); Spacer(minLength: 4); Image(systemName: event.symbol.isEmpty ? "calendar" : event.symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(Color(hex: event.colorHex)) }
                    if !event.location.isEmpty { Label(event.location, systemImage: "location").font(.system(size: 10)).foregroundStyle(Palette.muted).lineLimit(1) }
                    else if !event.notes.isEmpty { Text(event.notes).font(.system(size: 10)).foregroundStyle(Palette.muted).lineLimit(1) }
                }.padding(.vertical, 9)
            }.padding(.leading, 11).padding(.trailing, 12).background(Color(hex: event.colorHex).opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }
}
