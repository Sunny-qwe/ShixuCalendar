import SwiftUI
import SwiftData
import CloudKit
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var editName = false
    @State private var name = ""
    var body: some View {
        ScrollView {
            VStack(spacing: 17) {
                PageHeader(title: "设置") { NavigationLink { NotificationCenterView() } label: { Image(systemName: "bell").font(.title3).foregroundStyle(.primary) }.accessibilityLabel("通知中心") }
                Button { name = settings.displayName; editName = true } label: {
                    HStack(spacing: 14) {
                        ProfileAvatarView(size: 57)
                        VStack(alignment: .leading, spacing: 5) { Text(settings.displayName).font(.system(size: 18, weight: .semibold)); Text("记录每一个重要时刻").font(.system(size: 12)).foregroundStyle(Palette.muted) }
                        Spacer(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.muted)
                    }.foregroundStyle(.primary).appCard().contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.horizontal, 20)
                VStack(spacing: 0) {
                    SettingsLink(symbol: "person.crop.square", title: "账号与同步") { DataManagementView() }
                    SettingsLink(symbol: "paintpalette", title: "主题外观", detail: appearanceName) { ThemeSettingsView() }
                    SettingsLink(symbol: "bell", title: "通知设置") { NotificationSettingsView() }
                    SettingsLink(symbol: "calendar", title: "日历管理") { CalendarManagementView() }
                    SettingsLink(symbol: "slider.horizontal.3", title: "日历偏好") { CalendarPreferencesView() }
                    SettingsLink(symbol: "person.2", title: "共享与协作") { SharingSettingsView() }
                    SettingsLink(symbol: "lock.shield", title: "隐私与数据", showsDivider: false) { PrivacySettingsView() }
                }.appCard(padding: 0).padding(.horizontal, 20)
                VStack(spacing: 0) {
                    SettingsLink(symbol: "timer", title: "专注与习惯") { FocusHubView() }
                    SettingsLink(symbol: "flag", title: "目标与项目") { GoalsView() }
                    SettingsLink(symbol: "chart.bar.xaxis", title: "时间统计") { StatisticsView() }
                    SettingsLink(symbol: "gift", title: "生日与倒计时") { ImportantDatesView() }
                    SettingsLink(symbol: "person.crop.rectangle", title: "导入联系人生日") { ContactBirthdayImportView() }
                    SettingsLink(symbol: "square.grid.2x2", title: "桌面小组件", showsDivider: false) { WidgetHelpView() }
                }.appCard(padding: 0).padding(.horizontal, 20)
                VStack(spacing: 0) { SettingsLink(symbol: "externaldrive", title: "备份、导入与导出") { DataManagementView() }; SettingsLink(symbol: "info.circle", title: "关于时序", detail: "1.1", showsDivider: false) { AboutView() } }.appCard(padding: 0).padding(.horizontal, 20)
                Text("让时间更有序，让生活更从容").font(.system(size: 12)).foregroundStyle(Palette.muted).padding(.vertical, 10)
            }.padding(.bottom, 26)
        }.pageBackground().navigationBarHidden(true).alert("修改昵称", isPresented: $editName) { TextField("昵称", text: $name); Button("保存") { let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines); if !trimmed.isEmpty { settings.displayName = String(trimmed.prefix(30)) } }; Button("取消", role: .cancel) {} }
    }
    private var appearanceName: String { settings.appearance == "system" ? "跟随系统" : settings.appearance == "dark" ? "深色" : "浅色" }
}

struct SettingsRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(configuration.isPressed ? Color.primary.opacity(0.06) : Color.primary.opacity(0.001))
            .contentShape(Rectangle())
    }
}

struct SettingsLink<Destination: View>: View {
    var symbol: String
    var title: String
    var detail: String = ""
    var showsDivider = true
    @ViewBuilder var destination: Destination
    var body: some View {
        VStack(spacing: 0) {
            NavigationLink { destination.navigationBarHidden(false) } label: {
                HStack(spacing: 13) {
                    Image(systemName: symbol).font(.system(size: 18)).frame(width: 22)
                    Text(title).font(.system(size: 15))
                    Spacer(minLength: 8)
                    if !detail.isEmpty {
                        Text(detail).font(.system(size: 12)).foregroundStyle(Palette.muted)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.muted)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .background(Color.primary.opacity(0.001))
                .contentShape(Rectangle())
            }
            .buttonStyle(SettingsRowButtonStyle())
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityIdentifier("settings.row.\(symbol)")
            if showsDivider { Divider().opacity(0.5).padding(.leading, 51) }
        }
    }
}

struct CalendarPreferencesView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    var body: some View {
        Form {
            Section("日期显示") {
                Toggle("周一为一周开始", isOn: $settings.weekStartsMonday)
                Toggle("显示农历", isOn: $settings.showLunar).accessibilityIdentifier("settings.showLunar")
                Toggle("显示节日", isOn: $settings.showHolidays).accessibilityIdentifier("settings.showHolidays")
                Text("农历与节日默认开启，显示常见传统节日和常用公历节日。点选日期后可查看当天节日。").font(.caption).foregroundStyle(.secondary)
                Toggle("显示周数", isOn: $settings.showWeekNumbers)
                Toggle("24 小时制", isOn: $settings.use24Hour)
            }
            Section("时区") {
                Picker("日历时区", selection: $settings.timeZoneID) { ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) } }.pickerStyle(.navigationLink)
                Button("使用设备时区：\(TimeZone.current.identifier)") { settings.timeZoneID = TimeZone.current.identifier }
                Text("日程保留原始时区，显示时转换为所选时区。旅行期间可随时切换。").font(.caption).foregroundStyle(.secondary)
            }
            Section("工作时间") {
                Picker("开始", selection: $settings.workStart) { ForEach(0..<24) { Text(String(format: "%02d:00", $0)).tag($0) } }
                Picker("结束", selection: $settings.workEnd) { ForEach((settings.workStart + 1)...24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) } }
                ForEach(1...7, id: \.self) { day in
                    Toggle(Calendar(identifier: .gregorian).weekdaySymbols[day - 1], isOn: Binding(get: { settings.workdays.contains(day) }, set: { active in if active { settings.workdays.append(day) } else { settings.workdays.removeAll { $0 == day } } }))
                }
            }
        }.scrollContentBackground(.hidden).pageBackground().navigationTitle("日历偏好").navigationBarTitleDisplayMode(.inline).onChange(of: settings.workStart) { _, value in if settings.workEnd <= value { settings.workEnd = min(24, value + 1) } }.onDisappear { WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) } }
    }
}

struct PrivacySettingsView: View {
    @Environment(\.modelContext) private var context
    @State private var deleteConfirmation = false
    @State private var errorMessage: String?
    var body: some View {
        Form {
            Section("你的数据由你掌握") {
                Label("离线数据保存在设备的 SwiftData 数据库", systemImage: "externaldrive")
                Label("新建日程默认私密", systemImage: "lock")
                Label("无需注册、无广告、无行为分析", systemImage: "hand.raised")
                Text("iCloud 同步、位置天气、系统日历与共享均需主动开启。自然语言解析在本机运行，不会发送给 AI 服务。").font(.footnote).foregroundStyle(.secondary)
            }
            Section { NavigationLink("导出我的全部数据") { DataManagementView() }; Button("打开系统权限设置") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } } }
            Section { NavigationLink("管理与撤销已发布共享") { SharingSettingsView() }; Button("清除本机全部数据", role: .destructive) { deleteConfirmation = true }; Text("启用 iCloud 后删除会同步至你的其他设备。建议先导出备份，并在共享日历中撤销已发布的共享；清除本机数据不会删除已发布的共享快照。").font(.caption).foregroundStyle(.secondary) }
            if let errorMessage { Section { ErrorBanner(message: errorMessage) } }
        }.scrollContentBackground(.hidden).pageBackground().navigationTitle("隐私与数据").navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("永久清除所有日程、任务、习惯和统计？此操作无法撤销。", isPresented: $deleteConfirmation, titleVisibility: .visible) { Button("清除全部数据", role: .destructive) { do { try DataBackup.deleteAll(context: context); UserDefaults.standard.set(true, forKey: "shixu.seed.v1"); UserDefaults.standard.removeObject(forKey: "savedCommonLocations"); UserDefaults.standard.removeObject(forKey: "weatherLocationConsent"); UNUserNotificationCenter.current().removeAllPendingNotificationRequests(); UNUserNotificationCenter.current().removeAllDeliveredNotifications(); WidgetBridge.update(context: context) } catch { errorMessage = error.localizedDescription } } }
    }
}

struct WidgetHelpView: View {
    var body: some View {
        Group {
            if BuildCapabilities.widgets { EnabledWidgetHelpView() }
            else { ContentUnavailableView("此安装包未包含小组件", systemImage: "square.grid.2x2", description: Text("小组件需要额外签名和共享容器配置。日历、待办与倒计时仍可在 App 内使用。")) }
        }.navigationTitle("桌面小组件").navigationBarTitleDisplayMode(.inline)
    }
}

private struct EnabledWidgetHelpView: View {
    @Environment(\.modelContext) private var context
    @State private var refreshed = false
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 12) { Text("今天 · 日程一目了然").font(.headline); HStack { Image(systemName: "calendar").font(.system(size: 48)).foregroundStyle(Palette.blue); Text("今日安排与重要倒计时，\n就在桌面和锁定屏幕。").foregroundStyle(.secondary) } }.frame(maxWidth: .infinity, alignment: .leading).appCard()
            Text("1. 长按 iPhone 主屏幕空白处"); Text("2. 点击「编辑」→「添加小组件」"); Text("3. 搜索「时序 Calendar」并选择尺寸"); Text("4. 锁定屏幕可添加矩形日程组件")
            Text("日程更新后会刷新组件内容。iOS 可能根据电量和使用情况延迟组件刷新；打开 App 可更新快照。").font(.footnote).foregroundStyle(Palette.muted)
            PrimaryButton(title: refreshed ? "已提交刷新" : "刷新小组件") { WidgetBridge.update(context: context); refreshed = true }
        }.padding(20) }.pageBackground().navigationTitle("桌面小组件").navigationBarTitleDisplayMode(.inline)
    }
}

struct AboutView: View {
    var body: some View {
        VStack(spacing: 18) { Image(systemName: "calendar.badge.clock").font(.system(size: 75)).foregroundStyle(Palette.blue.gradient); Text("时序 Calendar").font(.title.bold()); Text("让时间更有序").foregroundStyle(Palette.muted); Text("版本 1.0 · iOS 原生应用").font(.footnote).foregroundStyle(Palette.muted); Text("记录每一个重要时刻，\n让生活更有条理。").multilineTextAlignment(.center).padding(.top, 24); Link("天气数据：Open-Meteo（CC BY 4.0）", destination: URL(string: "https://open-meteo.com/")!).font(.footnote); Spacer() }.padding(.top, 55).frame(maxWidth: .infinity).pageBackground().navigationTitle("关于时序").navigationBarTitleDisplayMode(.inline)
    }
}
