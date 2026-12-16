import SwiftUI
import SwiftData

struct RecentlyDeletedView: View {
    @Environment(\.modelContext) private var context
    @Query private var events: [CalendarEvent]
    @Query private var tasks: [TodoItem]
    @State private var permanentlyDelete = false
    @State private var message: String?
    @State private var error: String?
    private var deletedEvents: [CalendarEvent] { events.filter { $0.deletedAt != nil }.sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) } }
    private var deletedTasks: [TodoItem] { tasks.filter { $0.deletedAt != nil && $0.parentID == nil }.sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) } }
    var body: some View {
        List {
            Section { Text("删除的日程和待办保留在这里，直到你主动永久清除。恢复后会重新安排提醒。").font(.footnote).foregroundStyle(.secondary) }
            if deletedEvents.isEmpty && deletedTasks.isEmpty { EmptyState(symbol: "trash", title: "最近删除是空的", message: "意外删除的日程和待办可以在这里恢复。") }
            if !deletedEvents.isEmpty {
                Section("日程") { ForEach(deletedEvents) { event in
                    HStack { VStack(alignment: .leading, spacing: 5) { Text(event.title).font(.subheadline); Text(event.startAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Palette.muted) }; Spacer(); Button("恢复") { event.deletedAt = nil; event.updatedAt = .now; persist("日程已恢复") }.font(.footnote).buttonStyle(.bordered) }
                } }
            }
            if !deletedTasks.isEmpty {
                Section("待办") { ForEach(deletedTasks) { task in
                    HStack { VStack(alignment: .leading, spacing: 5) { Text(task.title).font(.subheadline); Text(task.deletedAt?.formatted(date: .abbreviated, time: .shortened) ?? "").font(.caption).foregroundStyle(Palette.muted) }; Spacer(); Button("恢复") { for item in tasks where item.id == task.id || item.parentID == task.id { item.deletedAt = nil; item.updatedAt = .now }; persist("待办及子任务已恢复") }.font(.footnote).buttonStyle(.bordered) }
                } }
            }
            if let message { Label(message, systemImage: "checkmark.circle").foregroundStyle(Palette.green).font(.footnote) }
            if let error { ErrorBanner(message: error) }
            if !deletedEvents.isEmpty || !deletedTasks.isEmpty { Section { Button("永久清除最近删除", role: .destructive) { permanentlyDelete = true } } }
        }.scrollContentBackground(.hidden).pageBackground().navigationTitle("最近删除").navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("永久清除所有已删除日程和待办？无法恢复。", isPresented: $permanentlyDelete, titleVisibility: .visible) { Button("永久清除", role: .destructive) { clearDeleted() } }
    }
    private func persist(_ text: String) { do { try context.save(); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) }; message = text; error = nil } catch { context.rollback(); self.error = error.localizedDescription } }
    private func clearDeleted() {
        let ids = Set(deletedTasks.map(\.id))
        let removedTasks = tasks.filter { $0.deletedAt != nil || $0.parentID.map(ids.contains) == true }
        let attachments = deletedEvents.flatMap(\.attachmentPaths) + removedTasks.flatMap(\.attachmentPaths)
        for event in deletedEvents { context.delete(event) }
        for task in removedTasks { context.delete(task) }
        do { try context.save(); AttachmentStore.removeIfUnreferenced(attachments, context: context); WidgetBridge.update(context: context); Task { await NotificationService.shared.reschedule(context: context) }; message = "已永久清除"; error = nil }
        catch { context.rollback(); self.error = error.localizedDescription }
    }
}
