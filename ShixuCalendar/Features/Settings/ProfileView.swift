import SwiftUI
import SwiftData
import PhotosUI

struct ProfileView: View {
    @Environment(CalendarNavigation.self) private var nav
    @EnvironmentObject private var settings: AppSettings
    @Query private var tasks: [TodoItem]
    @Query private var events: [CalendarEvent]
    @Query private var sessions: [FocusSession]
    @State private var editingName = false
    @State private var draftName = ""
    @State private var showingProfileActions = false
    @State private var showingAvatarPicker = false
    @State private var avatarItem: PhotosPickerItem?
    private var completedCount: Int { tasks.filter { $0.isCompleted && $0.deletedAt == nil }.count }
    private var focusMinutes: Int { Int(sessions.filter { $0.kind == "focus" }.reduce(0) { $0 + $1.durationMinutes }) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                PageHeader(title: "设置") { Button { nav.presentation = .notifications } label: { Image(systemName: "bell").font(.system(size: 20)).foregroundStyle(.primary) }.accessibilityLabel("通知中心") }
                Button { showingProfileActions = true } label: {
                    HStack(spacing: 13) {
                        ProfileAvatarView(size: 54, showsCameraBadge: true)
                        VStack(alignment: .leading, spacing: 5) { Text(settings.displayName).font(.system(size: 18, weight: .semibold)); Text("记录每一个重要时刻").font(.system(size: 11)).foregroundStyle(Palette.muted) }
                        Spacer(); Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    }.foregroundStyle(.primary).appCard().contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.horizontal, 20)
                    .accessibilityLabel("个人资料，点按更换头像或修改昵称")
                HStack(spacing: 0) {
                    profileStat("\(events.filter { $0.deletedAt == nil }.count)", caption: "记录日程", symbol: "calendar") { nav.tab = .calendar }
                    profileStat("\(completedCount)", caption: "完成待办", symbol: "checkmark.circle") { nav.tab = .tasks }
                    profileStat("\(focusMinutes)", caption: "专注分钟", symbol: "timer") { nav.profileDestination = .focus }
                }.appCard().padding(.horizontal, 20)
                efficiencyToolsGrid.padding(.horizontal, 20)
                VStack(spacing: 0) {
                    SettingsLink(symbol: "person.crop.square", title: "账号与同步") { DataManagementView() }
                    SettingsLink(symbol: "paintpalette", title: "主题外观", detail: settings.appearance == "system" ? "跟随系统" : settings.appearance == "dark" ? "深色模式" : "浅色模式") { ThemeSettingsView() }
                    SettingsLink(symbol: "bell", title: "通知设置") { NotificationSettingsView() }
                    SettingsLink(symbol: "calendar", title: "日历管理") { CalendarManagementView() }
                    SettingsLink(symbol: "person.2", title: "共享与协作") { SharingSettingsView() }
                    SettingsLink(symbol: "lock.shield", title: "隐私与安全", showsDivider: false) { PrivacySettingsView() }
                }.appCard(padding: 0).padding(.horizontal, 20)
                VStack(spacing: 0) {
                    SettingsLink(symbol: "slider.horizontal.3", title: "日历偏好") { CalendarPreferencesView() }
                    SettingsLink(symbol: "calendar.badge.plus", title: "节假日与日历订阅") { CalendarSubscriptionsView() }
                    SettingsLink(symbol: "person.crop.circle.badge.plus", title: "导入联系人生日") { ContactBirthdayImportView() }
                    SettingsLink(symbol: "square.grid.2x2", title: "桌面小组件") { WidgetHelpView() }
                    SettingsLink(symbol: "externaldrive", title: "备份与数据") { DataManagementView() }
                    SettingsLink(symbol: "trash", title: "最近删除") { RecentlyDeletedView() }
                    SettingsLink(symbol: "info.circle", title: "关于时序", detail: "1.1", showsDivider: false) { AboutView() }
                }.appCard(padding: 0).padding(.horizontal, 20)
                Text("记录每一个重要时刻，让生活更有条理。").font(.system(size: 11)).foregroundStyle(Palette.muted).padding(.vertical, 10)
            }.padding(.bottom, 20)
        }.scrollIndicators(.hidden)
            .alert("修改昵称", isPresented: $editingName) { TextField("昵称", text: $draftName); Button("取消", role: .cancel) { }; Button("保存") { if !draftName.trimmed.isEmpty { settings.displayName = String(draftName.trimmed.prefix(30)) } } }
            .confirmationDialog("个人资料", isPresented: $showingProfileActions, titleVisibility: .visible) {
                Button("更换头像") { Task { try? await Task.sleep(nanoseconds: 350_000_000); showingAvatarPicker = true } }
                Button("修改昵称") { draftName = settings.displayName; Task { try? await Task.sleep(nanoseconds: 350_000_000); editingName = true } }
                if settings.avatarData != nil { Button("恢复默认头像", role: .destructive) { settings.avatarData = nil } }
                Button("取消", role: .cancel) { }
            }
            .photosPicker(isPresented: $showingAvatarPicker, selection: $avatarItem, matching: .images)
            .onChange(of: avatarItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let resized = Self.resizedAvatarData(from: data) {
                        settings.avatarData = resized
                    }
                    avatarItem = nil
                }
            }
            .navigationDestination(isPresented: Binding(get: { nav.profileDestination != nil }, set: { if !$0 { nav.profileDestination = nil } })) { profileDestination.toolbar(.visible, for: .navigationBar) }
    }

    private var efficiencyToolsGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)
        return LazyVGrid(columns: columns, spacing: 10) {
            toolTile(symbol: "sparkles", title: "智能计划", color: Palette.purple) { OfflinePlanningView() }
            toolTile(symbol: "timer", title: "专注计时", color: Palette.blue) { FocusHubView() }
            toolTile(symbol: "leaf", title: "习惯打卡", color: Palette.green) { HabitsView() }
            toolTile(symbol: "flag", title: "目标项目", color: Palette.orange) { GoalsView() }
            toolTile(symbol: "chart.bar.xaxis", title: "时间统计", color: Palette.blue) { StatisticsView() }
            toolTile(symbol: "gift", title: "生日倒计时", color: Palette.pink) { ImportantDatesView() }
        }
    }

    private func toolTile<Destination: View>(symbol: String, title: String, color: Color, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink { destination().navigationBarHidden(false) } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(color)
                    .frame(width: 34, height: 34)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .appCard(padding: 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.tool.\(symbol)")
    }

    private func profileStat(_ value: String, caption: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(value).font(.system(size: 21, weight: .semibold, design: .rounded)).foregroundStyle(settings.accent)
                Label(caption, systemImage: symbol).font(.system(size: 10)).foregroundStyle(Palette.muted)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(caption) \(value)，点按查看")
    }

    /// Downscale picked photos so the avatar stays small in UserDefaults.
    private static func resizedAvatarData(from data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let maxSide: CGFloat = 512
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        guard scale < 1 else { return image.jpegData(compressionQuality: 0.85) ?? data }
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.85)
    }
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

struct ProfileAvatarView: View {
    @EnvironmentObject private var settings: AppSettings
    var size: CGFloat = 54
    var showsCameraBadge = false
    var body: some View {
        Group {
            if let data = settings.avatarData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image("ProfileAvatar").resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 2))
        .overlay(alignment: .bottomTrailing) {
            if showsCameraBadge {
                Image(systemName: "camera.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(settings.accent, in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                    .offset(x: 2, y: 2)
            }
        }
    }
}
