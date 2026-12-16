import SwiftUI
import SwiftData

struct ProfileView: View {
    @Environment(CalendarNavigation.self) private var nav
    @EnvironmentObject private var settings: AppSettings
    @Query private var tasks: [TodoItem]
    @Query private var events: [CalendarEvent]
    @Query private var sessions: [FocusSession]
    @State private var editingName = false
    @State private var draftName = ""
    private var completedCount: Int { tasks.filter { $0.isCompleted && $0.deletedAt == nil }.count }
    private var focusMinutes: Int { Int(sessions.filter { $0.kind == "focus" }.reduce(0) { $0 + $1.durationMinutes }) }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                PageHeader(title: "设置") { Button { nav.presentation = .notifications } label: { Image(systemName: "bell").font(.system(size: 20)).foregroundStyle(.primary) }.accessibilityLabel("通知中心") }
                Button { draftName = settings.displayName; editingName = true } label: {
                    HStack(spacing: 13) {
                        Image("ProfileAvatar").resizable().scaledToFill().frame(width: 54, height: 54).clipShape(Circle()).overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 2))
                        VStack(alignment: .leading, spacing: 5) { Text(settings.displayName).font(.system(size: 18, weight: .semibold)); Text("记录每一个重要时刻").font(.system(size: 11)).foregroundStyle(Palette.muted) }
                        Spacer(); Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    }.foregroundStyle(.primary).appCard().contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.horizontal, 20)
                HStack(spacing: 0) {
                    profileStat("\(events.filter { $0.deletedAt == nil }.count)", caption: "记录日程", symbol: "calendar")
                    profileStat("\(completedCount)", caption: "完成待办", symbol: "checkmark.circle")
                    profileStat("\(focusMinutes)", caption: "专注分钟", symbol: "timer")
                }.appCard().padding(.horizontal, 20)
                VStack(spacing: 0) {
                    SettingsLink(symbol: "person.crop.square", title: "账号与同步") { DataManagementView() }
                    SettingsLink(symbol: "paintpalette", title: "主题外观", detail: settings.appearance == "system" ? "跟随系统" : settings.appearance == "dark" ? "深色模式" : "浅色模式") { ThemeSettingsView() }
                    SettingsLink(symbol: "bell", title: "通知设置") { NotificationSettingsView() }
                    SettingsLink(symbol: "calendar", title: "日历管理") { CalendarManagementView() }
                    SettingsLink(symbol: "person.2", title: "共享与协作") { SharingSettingsView() }
                    SettingsLink(symbol: "lock.shield", title: "隐私与安全", showsDivider: false) { PrivacySettingsView() }
                }.appCard(padding: 0).padding(.horizontal, 20)
                VStack(spacing: 0) {
                    SettingsLink(symbol: "sparkles", title: "智能计划", detail: "本机分析") { OfflinePlanningView() }
                    SettingsLink(symbol: "timer", title: "专注计时") { FocusHubView() }
                    SettingsLink(symbol: "leaf", title: "习惯打卡") { HabitsView() }
                    SettingsLink(symbol: "flag", title: "目标与项目") { GoalsView() }
                    SettingsLink(symbol: "chart.bar.xaxis", title: "时间统计") { StatisticsView() }
                    SettingsLink(symbol: "gift", title: "生日与倒计时", showsDivider: false) { ImportantDatesView() }
                }.appCard(padding: 0).padding(.horizontal, 20)
                VStack(spacing: 0) {
                    SettingsLink(symbol: "slider.horizontal.3", title: "日历偏好") { CalendarPreferencesView() }
                    SettingsLink(symbol: "calendar.badge.plus", title: "节假日与日历订阅") { CalendarSubscriptionsView() }
                    SettingsLink(symbol: "person.crop.circle.badge.plus", title: "导入联系人生日") { ContactBirthdayImportView() }
                    SettingsLink(symbol: "square.grid.2x2", title: "桌面小组件") { WidgetHelpView() }
                    SettingsLink(symbol: "externaldrive", title: "备份与数据") { DataManagementView() }
                    SettingsLink(symbol: "trash", title: "最近删除") { RecentlyDeletedView() }
                    SettingsLink(symbol: "info.circle", title: "关于时序", detail: "1.0", showsDivider: false) { AboutView() }
                }.appCard(padding: 0).padding(.horizontal, 20)
                Text("记录每一个重要时刻，让生活更有条理。").font(.system(size: 11)).foregroundStyle(Palette.muted).padding(.vertical, 10)
            }.padding(.bottom, 20)
        }.scrollIndicators(.hidden)
            .alert("修改昵称", isPresented: $editingName) { TextField("昵称", text: $draftName); Button("取消", role: .cancel) { }; Button("保存") { if !draftName.trimmed.isEmpty { settings.displayName = String(draftName.trimmed.prefix(30)) } } }
            .navigationDestination(isPresented: Binding(get: { nav.profileDestination != nil }, set: { if !$0 { nav.profileDestination = nil } })) { profileDestination.toolbar(.visible, for: .navigationBar) }
    }

    private func profileStat(_ value: String, caption: String, symbol: String) -> some View { VStack(spacing: 6) { Text(value).font(.system(size: 21, weight: .semibold, design: .rounded)).foregroundStyle(settings.accent); Label(caption, systemImage: symbol).font(.system(size: 10)).foregroundStyle(Palette.muted) }.frame(maxWidth: .infinity) }
    @ViewBuilder private var profileDestination: some View {
        switch nav.profileDestination {
        case .focus: FocusHubView()
        case .habits: HabitsView()
        case .goals: GoalsView()
        case .statistics: StatisticsView()
        case .importantDates: ImportantDatesView()
        case .theme: ThemeSettingsView()
        case .calendars: CalendarManagementView()
        case .data: DataManagementView()
        case .sharing: SharingSettingsView()
        case .settings: SettingsView()
        case nil: EmptyView()
        }
    }
}
