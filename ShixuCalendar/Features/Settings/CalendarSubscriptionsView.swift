import SwiftUI
import SwiftData

struct CalendarSubscriptionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CalendarFolder.createdAt) private var calendars: [CalendarFolder]
    @ObservedObject private var service = CalendarSubscriptionService.shared
    @State private var adding = false
    @State private var removing: CalendarFolder?
    @State private var confirmRemove = false
    @State private var message: String?
    @State private var errorMessage: String?
    private var subscriptions: [CalendarFolder] { calendars.filter { !$0.subscriptionURL.isEmpty } }

    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            Text("订阅国家/地区节假日、学校或团队的公开 ICS 日历，刷新后日程会自动加入日历视图。").font(.subheadline).foregroundStyle(Palette.muted)
            if let message { Label(message, systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Palette.green) }
            if let errorMessage { ErrorBanner(message: errorMessage) }
            if subscriptions.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "globe.asia.australia").font(.system(size: 38)).foregroundStyle(Palette.blue)
                    Text("还没有订阅日历").font(.headline)
                    Text("准备好可信的 HTTPS 日历链接，即可添加订阅。").font(.subheadline).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity).padding(.vertical, 22).appCard()
            }
            ForEach(subscriptions) { folder in subscriptionCard(folder) }
            Button { adding = true } label: { Label("添加订阅日历", systemImage: "plus.circle.fill").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).padding(17) }.buttonStyle(.plain).foregroundStyle(Palette.blue).appCard(padding: 0)
            Text("订阅日历在你点按刷新时联网更新。来自订阅源的修改和移除会同步到本机；如需长期保留某个日程，请先复制到个人日历。").font(.footnote).foregroundStyle(Palette.muted)
        }.padding(20) }
        .pageBackground().navigationTitle("订阅日历").navigationBarTitleDisplayMode(.inline)
        .refreshable { await refreshAll() }
        .sheet(isPresented: $adding) { CalendarSubscriptionEditor { count in message = "已订阅并导入 \(count) 条日程"; errorMessage = nil } }
        .confirmationDialog("取消订阅并移除此来源的日程？个人创建或复制的日程会保留。", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("取消订阅并移除日程", role: .destructive) {
                guard let removing else { return }
                do { try service.remove(removing, context: context); message = "已取消订阅"; errorMessage = nil } catch { errorMessage = error.localizedDescription }
                self.removing = nil
            }
            Button("保留订阅", role: .cancel) { removing = nil }
        }
    }

    private func subscriptionCard(_ folder: CalendarFolder) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                Image(systemName: folder.symbol).font(.title3).foregroundStyle(Color(hex: folder.colorHex)).frame(width: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(folder.name).font(.system(size: 16, weight: .semibold))
                    if let date = folder.lastSubscriptionSync { Text("上次更新 " + date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Palette.muted) }
                    else { Text("尚未更新").font(.caption).foregroundStyle(Palette.muted) }
                }
                Spacer()
                Toggle("显示\(folder.name)", isOn: Binding(get: { folder.isVisible }, set: { value in folder.isVisible = value; folder.updatedAt = .now; persist() })).labelsHidden()
            }
            Text(folder.subscriptionURL).font(.caption).foregroundStyle(Palette.muted).lineLimit(2).textSelection(.enabled)
            Divider().overlay(Palette.muted.opacity(0.15))
            HStack {
                Button { Task { await refresh(folder) } } label: {
                    if service.refreshing.contains(folder.id) { ProgressView().controlSize(.small) }
                    else { Label("刷新订阅", systemImage: "arrow.clockwise") }
                }.disabled(service.refreshing.contains(folder.id))
                Spacer()
                Button("取消订阅", role: .destructive) { removing = folder; confirmRemove = true }.disabled(service.refreshing.contains(folder.id))
            }.font(.subheadline)
        }.appCard()
    }

    private func persist() { do { try context.save(); WidgetBridge.update(context: context) } catch { context.rollback(); errorMessage = error.localizedDescription } }
    private func refresh(_ folder: CalendarFolder) async {
        do { let count = try await service.refresh(folder, context: context); message = "\(folder.name)已更新，共 \(count) 条日程"; errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }
    private func refreshAll() async {
        errorMessage = nil
        var failures: [String] = []
        let folders = subscriptions
        for folder in folders where !service.refreshing.contains(folder.id) {
            do { _ = try await service.refresh(folder, context: context) } catch { failures.append(folder.name + "：" + error.localizedDescription) }
        }
        if failures.isEmpty { message = folders.isEmpty ? nil : "订阅日历已更新" }
        else { message = nil; errorMessage = failures.joined(separator: "\n") }
    }
}

private struct CalendarSubscriptionEditor: View {
    var onAdded: (Int) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var service = CalendarSubscriptionService.shared
    @State private var name = ""
    @State private var address = ""
    @State private var colorHex = "55CBB3"
    @State private var errorMessage: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("订阅信息") {
                    TextField("名称，例如：国家/地区节假日", text: $name)
                    TextField("https:// 日历订阅链接", text: $address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    ColorPickerRow(hex: $colorHex)
                }.disabled(service.isAdding)
                Section {
                    Text("仅在你添加和刷新时，App 会直接向此地址下载日历，单次上限 10 MB。请使用可信来源；订阅链接会保存在日历数据中，并随你主动启用的备份或同步保存。").font(.footnote).foregroundStyle(Palette.muted)
                    Text("订阅源可能修改或删除已发布的日程。刷新时会按来源更新；个人日程不会被覆盖。").font(.footnote).foregroundStyle(Palette.muted)
                }
                if service.isAdding { Section { ProgressView("正在下载并校验日历…") } }
                if let errorMessage { Section { ErrorBanner(message: errorMessage) } }
            }.scrollContentBackground(.hidden).pageBackground().navigationTitle("添加订阅").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() }.disabled(service.isAdding) }
                ToolbarItem(placement: .topBarTrailing) { Button("添加") { add() }.fontWeight(.semibold).disabled(service.isAdding || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
            .interactiveDismissDisabled(service.isAdding)
        }
    }
    private func add() {
        Task {
            do { let count = try await service.subscribe(name: name, address: address, colorHex: colorHex, context: context); onAdded(count); dismiss() }
            catch { errorMessage = error.localizedDescription }
        }
    }
}
