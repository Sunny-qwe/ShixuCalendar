import SwiftUI
import SwiftData
import UserNotifications

struct NotificationSettingsView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var notifications = NotificationService.shared
    @State private var busy = false
    @State private var testMessage: String?
    @AppStorage("showSensitiveNotifications") private var showSensitiveContent = false

    var body: some View {
        Form {
            Section("系统通知") {
                HStack { Text("权限状态"); Spacer(); Text(permissionLabel).foregroundStyle(Palette.muted) }
                HStack { Text("已安排待发送提醒"); Spacer(); Text("\(notifications.scheduledCount) 条").foregroundStyle(Palette.muted) }
                Button(notifications.authorization == .denied ? "打开系统设置" : "开启通知权限") {
                    if notifications.authorization == .denied {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } else {
                        Task { _ = await notifications.requestAuthorization(); await notifications.reschedule(context: context) }
                    }
                }
                Text("系统拒绝通知、设备关机或系统限制后台活动时，提醒可能无法触达。事件创建和查看不受影响。").font(.footnote).foregroundStyle(.secondary)
            }

            Section("节日提醒") {
                Toggle("开启节日提醒", isOn: $settings.holidayNotifications)
                if settings.holidayNotifications {
                    Picker("提醒时机", selection: $settings.holidayReminderMode) {
                        Text("仅当天").tag(0)
                        Text("仅提前 1 天").tag(1)
                        Text("提前 1 天和当天").tag(2)
                    }
                    Picker("提醒时间", selection: $settings.holidayReminderHour) {
                        ForEach(7..<22, id: \.self) { hour in
                            Text(String(format: "%02d:00", hour)).tag(hour)
                        }
                    }
                }
                Text("离线提醒内置的中国传统节日、常见公历节日与大众西方节日，点击通知可直接跳转到节日当天。").font(.caption).foregroundStyle(.secondary)
            }

            Section("目标与里程碑") {
                Toggle("目标与里程碑截止提醒", isOn: $settings.goalReminders)
                if settings.goalReminders {
                    Picker("提前提醒", selection: $settings.goalReminderDays) {
                        Text("当天").tag(0)
                        Text("提前 1 天").tag(1)
                        Text("提前 3 天").tag(3)
                        Text("提前 7 天").tag(7)
                    }
                }
                Text("在上午 9 点提醒即将到期的进行中目标与未完成里程碑。").font(.caption).foregroundStyle(.secondary)
            }

            Section("计划摘要") {
                Toggle("每日早报（查看今日安排）", isOn: $settings.morningBriefing)
                if settings.morningBriefing {
                    Picker("早报时间", selection: $settings.morningBriefingHour) {
                        ForEach(5..<13, id: \.self) { hour in
                            Text(String(format: "%02d:00", hour)).tag(hour)
                        }
                    }
                }
                Toggle("每晚提醒查看明日安排", isOn: $settings.dailySummary)
                if settings.dailySummary {
                    Picker("晚报时间", selection: $settings.dailySummaryHour) {
                        ForEach(18..<24, id: \.self) { hour in
                            Text(String(format: "%02d:00", hour)).tag(hour)
                        }
                    }
                }
            }

            Section("锁屏隐私") {
                Toggle("在通知和小组件显示事件与待办标题", isOn: $showSensitiveContent)
                Text("关闭后，锁屏提醒与小组件隐藏标记为私密的日程标题及待办详情。设置仅保存在本机。更改后会刷新提醒和小组件。").font(.caption).foregroundStyle(.secondary)
            }

            Section("免打扰") {
                Toggle("通知免打扰时段", isOn: $settings.quietHours)
                if settings.quietHours {
                    Picker("开始", selection: $settings.quietStart) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                    }
                    Picker("结束", selection: $settings.quietEnd) {
                        ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                    }
                    Text("时段内提醒会静音，仍保留在通知列表。").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    busy = true
                    Task {
                        await notifications.reschedule(context: context, requestPermissionIfNeeded: true)
                        busy = false
                    }
                } label: {
                    HStack { Text("重新安排全部提醒"); Spacer(); if busy { ProgressView() } }
                }.disabled(busy)
                Button("发送测试通知（3 秒后）") {
                    Task {
                        let ok = await notifications.sendTestNotification()
                        testMessage = ok ? "测试通知已安排，3 秒后弹出。" : nil
                    }
                }
                if let testMessage {
                    Text(testMessage).font(.caption).foregroundStyle(Palette.green)
                }
                NavigationLink("打开通知中心") { NotificationCenterView() }
            }

            if let errorMessage = notifications.errorMessage {
                Section { ErrorBanner(message: errorMessage) }
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle("通知设置")
        .navigationBarTitleDisplayMode(.inline)
        .task { await notifications.refreshAuthorization() }
        .onChange(of: settings.holidayNotifications) { _, enabled in Task { await notifications.reschedule(context: context, requestPermissionIfNeeded: enabled) } }
        .onChange(of: settings.holidayReminderMode) { _, _ in Task { await notifications.reschedule(context: context) } }
        .onChange(of: settings.holidayReminderHour) { _, _ in Task { await notifications.reschedule(context: context) } }
        .onChange(of: settings.goalReminders) { _, enabled in Task { await notifications.reschedule(context: context, requestPermissionIfNeeded: enabled) } }
        .onChange(of: settings.goalReminderDays) { _, _ in Task { await notifications.reschedule(context: context) } }
        .onChange(of: settings.morningBriefing) { _, enabled in Task { await notifications.reschedule(context: context, requestPermissionIfNeeded: enabled) } }
        .onChange(of: settings.morningBriefingHour) { _, _ in Task { await notifications.reschedule(context: context) } }
        .onChange(of: settings.dailySummary) { _, enabled in Task { await notifications.reschedule(context: context, requestPermissionIfNeeded: enabled) } }
        .onChange(of: settings.dailySummaryHour) { _, _ in Task { await notifications.reschedule(context: context) } }
        .onChange(of: settings.quietHours) { _, _ in Task { await notifications.reschedule(context: context) } }
        .onChange(of: settings.quietStart) { _, _ in Task { await notifications.reschedule(context: context) } }
        .onChange(of: settings.quietEnd) { _, _ in Task { await notifications.reschedule(context: context) } }
        .onChange(of: showSensitiveContent) { _, _ in WidgetBridge.update(context: context); Task { await notifications.reschedule(context: context) } }
        .onDisappear { Task { await notifications.reschedule(context: context) } }
    }

    private var permissionLabel: String {
        switch notifications.authorization {
        case .authorized: return "已允许"
        case .provisional: return "静默通知"
        case .denied: return "已拒绝"
        case .ephemeral: return "临时允许"
        default: return "未开启"
        }
    }
}

struct NotificationCenterView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \AppNotice.date, order: .reverse) private var notices: [AppNotice]
    @Query private var tasks: [TodoItem]
    @State private var delivered: [UNNotification] = []
    @State private var errorMessage: String?
    @State private var showUnread = false
    var body: some View {
        ScrollView { VStack(spacing: 13) {
            Toggle("仅显示未读", isOn: $showUnread).font(.subheadline).padding(.horizontal, 4)
            if let errorMessage { ErrorBanner(message: errorMessage) }
            if notices.isEmpty && delivered.isEmpty { EmptyState(symbol: "bell.badge", title: "目前没有通知", message: "日程、待办、习惯、目标与节日提醒将在这里展示") }
            ForEach(notices.filter { !showUnread || !$0.isRead }) { item in
                VStack(alignment: .leading, spacing: 9) {
                    HStack { Image(systemName: item.isRead ? "bell" : "bell.badge").foregroundStyle(Palette.blue); Text(item.title).font(.subheadline.weight(.semibold)); Spacer(); Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(Palette.muted) }
                    Text(item.body).font(.footnote).foregroundStyle(.secondary)
                    HStack { if !item.isRead { Button("标记已读") { item.isRead = true; save() } }; if item.kind == "task", let task = tasks.first(where: { $0.id == item.relatedID && !$0.isCompleted }) { Button("完成任务") { do { try DataStore.toggleTask(task, context: context); item.isRead = true; save() } catch { errorMessage = error.localizedDescription } } }; Button("10 分钟后提醒") { Task { await snooze(item) } }; Spacer(); Button(role: .destructive) { context.delete(item); save() } label: { Image(systemName: "trash") } }.font(.caption)
                }.appCard()
            }
            ForEach(delivered, id: \.request.identifier) { notice in
                VStack(alignment: .leading, spacing: 9) {
                    HStack { Image(systemName: "bell.fill").foregroundStyle(Palette.purple); Text(notice.request.content.title).font(.subheadline.weight(.semibold)); Spacer(); Text(notice.date.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(Palette.muted) }
                    Text(notice.request.content.body).font(.footnote).foregroundStyle(.secondary)
                    HStack { Button("稍后 10 分钟") { Task { await NotificationService.shared.snooze(identifier: notice.request.identifier) } }; Spacer(); Button("移除") { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [notice.request.identifier]); delivered.removeAll { $0.request.identifier == notice.request.identifier } } }.font(.caption)
                }.appCard()
            }
        }.padding(20) }.pageBackground().navigationTitle("通知中心").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("全部已读") { for item in notices { item.isRead = true }; UNUserNotificationCenter.current().removeAllDeliveredNotifications(); delivered = []; save() } } }
            .task { delivered = await UNUserNotificationCenter.current().deliveredNotifications() }
    }
    private func save() { do { try context.save() } catch { errorMessage = error.localizedDescription } }
    private func snooze(_ item: AppNotice) async {
        guard await NotificationService.shared.requestAuthorization() else { errorMessage = "请先开启通知权限"; return }
        let content = UNMutableNotificationContent(); content.title = item.title; content.body = item.body; content.sound = .default
        do { try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "snooze.\(item.id.uuidString)", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false))) } catch { errorMessage = error.localizedDescription }
    }
}
