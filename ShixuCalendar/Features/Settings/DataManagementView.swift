import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import CloudKit
import EventKit

struct CalendarExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct DataManagementView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query private var events: [CalendarEvent]
    @State private var exporting = false
    @State private var importing = false
    @State private var document = CalendarExportDocument()
    @State private var documentType: UTType = .json
    @State private var filename = "时序Calendar_备份"
    @State private var message: String?
    @State private var errorMessage: String?
    @State private var cloudAccount = "正在检查"
    @State private var cloudChanged = false
    @State private var restoreReplace = false
    @State private var restoreData: Data?
    @State private var showRestoreConfirm = false
    @State private var busy = false
    var body: some View {
        Form {
            Section("iCloud 同步") {
                if BuildCapabilities.cloudKit {
                HStack { Text("iCloud 账户"); Spacer(); Text(cloudAccount).foregroundStyle(Palette.muted) }
                Toggle("启用个人 iCloud 同步", isOn: $settings.cloudEnabled)
                Text("开启后重启 App 生效，SwiftData 会在系统允许时自动同步到同一 Apple 账户的设备。首次配置需 Apple Developer 权限和正确的 CloudKit 容器。离线变更保存在本机，联网后由系统同步。").font(.footnote).foregroundStyle(.secondary)
                if cloudChanged { Label("请完全关闭并重新打开 App", systemImage: "arrow.clockwise").font(.footnote).foregroundStyle(Palette.blue) }
                Button("重新检查账户") { Task { await checkCloud() } }
                Text("系统不提供逐条同步进度。可在另一台设备检查是否收到数据，遇到版本冲突可先导出双方备份。").font(.caption).foregroundStyle(.secondary)
                Text("文件附件保存在本机，iCloud 仅同步附件引用。迁移附件请使用完整 JSON 备份；接收共享日历也不会下载附件。").font(.caption).foregroundStyle(.secondary)
                } else {
                    Label("当前安装包使用本机存储", systemImage: "internaldrive")
                    Text("可导出完整 JSON 备份或 ICS 日历迁移数据。iCloud 同步与共享需要配置开发者账户与云容器。").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("导出与备份") {
                Button { exportJSON() } label: { Label("完整 JSON 备份", systemImage: "externaldrive.badge.checkmark") }
                Button { exportICS() } label: { Label("导出 ICS 日历", systemImage: "calendar.badge.clock") }
                Button { exportCSV() } label: { Label("导出待办 CSV", systemImage: "tablecells") }
                Text("JSON 包含日历、日程、清单、任务、习惯、目标、专注、倒计时和通知记录。单个附件上限 20 MB。").font(.caption).foregroundStyle(.secondary)
            }
            Section("导入与恢复") {
                Toggle("恢复时替换当前数据", isOn: $restoreReplace)
                Button { importing = true } label: { Label("导入 JSON 备份或 ICS 文件", systemImage: "square.and.arrow.down") }
                Text(restoreReplace ? "替换前会再次确认；建议先备份当前数据。" : "默认按稳定 ID 合并，已存在的数据保留。ICS 支持标准重复规则。").font(.caption).foregroundStyle(.secondary)
                NavigationLink { SystemCalendarImportView() } label: { Label("导入系统日历", systemImage: "calendar.badge.plus") }
            }
            Section("桌面数据") {
                if BuildCapabilities.widgets { Button("刷新小组件") { WidgetBridge.update(context: context); message = "已提交小组件刷新" } }
                NavigationLink("共享日历") { SharingSettingsView() }
            }
            if busy { Section { ProgressView("正在处理数据…") } }
            if let message { Section { Label(message, systemImage: "checkmark.circle").foregroundStyle(Palette.green) } }
            if let errorMessage { Section { ErrorBanner(message: errorMessage) } }
        }.scrollContentBackground(.hidden).pageBackground().navigationTitle("数据与同步").navigationBarTitleDisplayMode(.inline)
            .task { await checkCloud() }
            .onChange(of: settings.cloudEnabled) { _, _ in cloudChanged = true }
            .fileExporter(isPresented: $exporting, document: document, contentType: documentType, defaultFilename: filename) { result in switch result { case .success: message = "文件已导出"; case .failure(let error): errorMessage = error.localizedDescription } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText, UTType(filenameExtension: "ics") ?? .data], allowsMultipleSelection: false) { result in
                do { guard let url = try result.get().first else { return }; let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }; let data = try Data(contentsOf: url); if url.pathExtension.lowercased() == "ics" { guard let text = String(data: data, encoding: .utf8) else { throw DataBackup.BackupError.invalid }; let count = try ICSService.importEvents(from: text, into: context); message = "已导入 \(count) 条日程"; WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) } } else { restoreData = data; showRestoreConfirm = true } } catch { errorMessage = error.localizedDescription }
            }
            .confirmationDialog(restoreReplace ? "确认替换当前全部数据？" : "确认合并此备份？已存在的数据不会覆盖。", isPresented: $showRestoreConfirm, titleVisibility: .visible) {
                Button(restoreReplace ? "替换并恢复" : "合并恢复", role: restoreReplace ? .destructive : nil) { restore() }
                Button("取消", role: .cancel) { restoreData = nil }
            }
    }
    private func exportJSON() { do { document = CalendarExportDocument(data: try DataBackup.export(context: context)); documentType = .json; let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; filename = "时序Calendar_备份_" + formatter.string(from: .now); exporting = true; errorMessage = nil } catch { errorMessage = error.localizedDescription } }
    private func exportICS() { let text = ICSService.export(events: events.filter { $0.deletedAt == nil }); document = CalendarExportDocument(data: Data(text.utf8)); documentType = UTType(filenameExtension: "ics") ?? .plainText; filename = "时序Calendar_日历.ics"; exporting = true }
    private func exportCSV() { do { document = CalendarExportDocument(data: Data(("\u{FEFF}" + (try DataBackup.csvTasks(context: context))).utf8)); documentType = .commaSeparatedText; filename = "时序Calendar_待办.csv"; exporting = true } catch { errorMessage = error.localizedDescription } }
    private func restore() { guard let data = restoreData else { return }; busy = true; do { let count = try DataBackup.restore(data: data, into: context, replace: restoreReplace); message = "已恢复 \(count) 条记录"; errorMessage = nil; Task { await NotificationService.shared.reschedule(context: context) } } catch { context.rollback(); errorMessage = error.localizedDescription }; restoreData = nil; busy = false }
    private func checkCloud() async { guard BuildCapabilities.cloudKit else { return }; do { switch try await CKContainer(identifier: "iCloud.com.shixu.calendar").accountStatus() { case .available: cloudAccount = "已登录"; case .noAccount: cloudAccount = "未登录"; case .restricted: cloudAccount = "访问受限"; case .couldNotDetermine: cloudAccount = "无法确定"; case .temporarilyUnavailable: cloudAccount = "暂不可用"; @unknown default: cloudAccount = "未知" } } catch { cloudAccount = "服务不可用"; errorMessage = error.localizedDescription } }
}

struct SystemCalendarImportView: View {
    @Environment(\.modelContext) private var context
    @State private var calendars: [EKCalendar] = []
    @State private var from = Date().addingTimeInterval(-30 * 86400)
    @State private var to = Date().addingTimeInterval(365 * 86400)
    @State private var errorMessage: String?
    @State private var message: String?
    @State private var loading = false
    var body: some View {
        Form {
            Section { Text("系统日历访问仅在你允许后进行。导入的是选定日期范围内的日程实例；不会修改系统日历。").font(.footnote).foregroundStyle(.secondary); Button("授权并读取日历") { loading = true; Task { do { if try await SystemCalendarService.shared.requestAccess() { calendars = SystemCalendarService.shared.availableCalendars(); errorMessage = nil } else { errorMessage = "尚未获得系统日历访问权限" } } catch { errorMessage = error.localizedDescription }; loading = false } }; if loading { ProgressView() } }
            Section("日期范围") { DatePicker("开始", selection: $from, displayedComponents: .date); DatePicker("结束", selection: $to, in: from..., displayedComponents: .date) }
            Section("选择要导入的日历") { ForEach(calendars, id: \.calendarIdentifier) { calendar in Button(calendar.title) { do { let count = try SystemCalendarService.shared.importCalendar(calendar, from: from, to: to, into: context); message = "已导入 \(count) 个日程"; WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) } } catch { errorMessage = error.localizedDescription } } } }
            if let message { Section { Text(message).foregroundStyle(Palette.green) } }
            if let errorMessage { Section { ErrorBanner(message: errorMessage); Button("打开系统权限设置") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } } } }
        }.scrollContentBackground(.hidden).pageBackground().navigationTitle("系统日历").navigationBarTitleDisplayMode(.inline)
    }
}
