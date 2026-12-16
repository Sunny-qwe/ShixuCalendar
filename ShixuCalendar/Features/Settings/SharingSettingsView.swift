import SwiftUI
import SwiftData

struct SharingSettingsView: View {
    var body: some View {
        Group {
            if BuildCapabilities.cloudKit { CloudSharingSettingsView() }
            else { ContentUnavailableView("当前安装包使用本机日历", systemImage: "icloud.slash", description: Text("iCloud 共享需要配置开发者账户与云容器。你可以使用 ICS 文件分享日程，或导出 JSON 备份。")) }
        }.navigationTitle("共享日历").navigationBarTitleDisplayMode(.inline)
    }
}

private struct CloudSharingSettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CalendarFolder.createdAt) private var calendars: [CalendarFolder]
    @Query private var events: [CalendarEvent]
    @StateObject private var service = SharingService.shared
    @State private var prepared: PreparedCalendarShare?
    @State private var errorMessage: String?
    @State private var busy = false
    @State private var selected: CalendarFolder?
    @State private var confirmUpload = false
    @State private var revokeCalendar: CalendarFolder?
    @State private var confirmRevoke = false
    @State private var shareURL = ""
    var body: some View {
        Form {
            Section("与家人和朋友一起安排") { Text("使用 iCloud 私密邀请共享日历。邀请人可设只读或编辑权限、移除成员，也可随时撤销共享。所有操作均由 CloudKit 验证权限。").font(.footnote).foregroundStyle(.secondary); Text("只发布所选日历中非私密的事件。请在事件详情中明确设置隐私；「仅忙闲」会隐藏标题、地点和备注。").font(.footnote).foregroundStyle(.secondary) }
            Section("我的日历") { ForEach(calendars) { calendar in
                VStack(alignment: .leading, spacing: 9) { HStack { Image(systemName: calendar.symbol).foregroundStyle(Color(hex: calendar.colorHex)); Text(calendar.name).font(.subheadline.weight(.semibold)); Spacer(); Text("\(events.filter { $0.calendarID == calendar.id && $0.deletedAt == nil && $0.privacy != "私密" }.count) 条可共享").font(.caption2).foregroundStyle(Palette.muted) }; HStack { Button("邀请 / 权限 / 发布更新") { selected = calendar; confirmUpload = true }; Spacer(); if UserDefaults.standard.string(forKey: "share.\(calendar.id.uuidString)") != nil { Button("撤销", role: .destructive) { revokeCalendar = calendar; confirmRevoke = true } } }.font(.caption) }.padding(.vertical, 5)
            } }
            Section("共享更新") { TextField("粘贴 iCloud 共享链接", text: $shareURL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled(); Button("接受邀请") { guard let url = URL(string: shareURL.trimmingCharacters(in: .whitespacesAndNewlines)) else { errorMessage = "请输入有效的 iCloud HTTPS 共享链接"; return }; run { try await service.acceptShareURL(url); try await service.refreshSharedCalendars(context: context) } }; Button("刷新共享日历") { run { try await service.refreshSharedCalendars(context: context) } }; Button("发布我对共享日历的修改") { run { try await service.publishSharedCalendarEdits(context: context) } }; Text("刷新会获取自己和收到的共享日历的远端更新。发布前请先刷新；双方都有修改时，本机安排保存在冲突副本供比较。只读成员无法发布。附件不随共享上传，更新需主动刷新。").font(.caption).foregroundStyle(.secondary) }
            if busy { Section { ProgressView("正在连接 iCloud…") } }
            Section { Label(service.status, systemImage: "icloud") }
            if let errorMessage = errorMessage ?? service.errorMessage { Section { ErrorBanner(message: errorMessage) } }
        }.disabled(busy).scrollContentBackground(.hidden).pageBackground().navigationTitle("共享日历").navigationBarTitleDisplayMode(.inline)
            .sheet(item: $prepared) { item in CloudSharingSheet(prepared: item) { error in errorMessage = error.localizedDescription } }
            .confirmationDialog("将所选日历中的非私密事件上传至 iCloud 并打开邀请管理？", isPresented: $confirmUpload, titleVisibility: .visible) { Button("上传并管理共享") { guard let selected else { return }; run { prepared = try await service.prepare(calendar: selected, events: events, context: context) } } }
            .confirmationDialog("撤销所有成员对此日历的访问？本机日程保留。", isPresented: $confirmRevoke, titleVisibility: .visible) { Button("撤销共享", role: .destructive) { guard let revokeCalendar else { return }; run { try await service.revoke(calendar: revokeCalendar) } } }
    }
    private func run(_ operation: @escaping () async throws -> Void) { busy = true; errorMessage = nil; Task { do { try await operation() } catch { errorMessage = error.localizedDescription }; busy = false } }
}
