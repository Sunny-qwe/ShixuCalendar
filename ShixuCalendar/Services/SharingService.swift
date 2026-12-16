import CloudKit
import SwiftUI
import SwiftData

struct PreparedCalendarShare: Identifiable {
    let id = UUID()
    let share: CKShare
    let container: CKContainer
}

@MainActor final class SharingService: ObservableObject {
    static let shared = SharingService()
    let container = CKContainer(identifier: "iCloud.com.shixu.calendar")
    @Published private(set) var status = "尚未共享"
    @Published private(set) var errorMessage: String?
    private let zoneName = "ShixuSharedCalendars"
    func prepare(calendar: CalendarFolder, events: [CalendarEvent], context: ModelContext) async throws -> PreparedCalendarShare {
        guard try await container.accountStatus() == .available else { throw SharingError.noAccount }
        let database = container.privateCloudDatabase
        let zone = CKRecordZone(zoneName: zoneName)
        _ = try await database.save(zone)
        let recordID = CKRecord.ID(recordName: calendar.id.uuidString, zoneID: zone.zoneID)
        let record: CKRecord
        do { record = try await database.record(for: recordID) } catch let error as CKError where error.code == .unknownItem { record = CKRecord(recordType: "ShixuCalendar", recordID: recordID) }
        let key = "ownerShare.\(calendar.id.uuidString)"
        if record.share != nil, record.recordChangeTag != nil, UserDefaults.standard.string(forKey: key + ".changeTag") != record.recordChangeTag { throw SharingError.needsRefresh }
        record["name"] = calendar.name as CKRecordValue
        record["color"] = calendar.colorHex as CKRecordValue
        record["calendarID"] = calendar.id.uuidString as CKRecordValue
        let ics = Self.shareableICS(events.filter { $0.calendarID == calendar.id && $0.deletedAt == nil }, namespace: key)
        guard ics.utf8.count < 800_000 else { throw SharingError.tooLarge }
        record["ics"] = ics as CKRecordValue
        record["modifiedAt"] = Date() as CKRecordValue
        let share: CKShare
        if let reference = record.share {
            guard let existing = try await database.record(for: reference.recordID) as? CKShare else { throw SharingError.invalidShare }
            share = existing
        } else { share = CKShare(rootRecord: record); share.publicPermission = .none }
        share[CKShare.SystemFieldKey.title] = calendar.name as CKRecordValue
        let modification = try await database.modifyRecords(saving: [record, share], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
        for (_, result) in modification.saveResults { _ = try result.get() }
        UserDefaults.standard.set(share.recordID.recordName, forKey: "share.\(calendar.id.uuidString)")
        Self.normalizeIdentifiers(events.filter { $0.calendarID == calendar.id }, namespace: key)
        try context.save()
        if let saved = modification.saveResults[recordID] { Self.remember(try saved.get(), key: key) }
        status = "共享内容已更新"
        return PreparedCalendarShare(share: share, container: container)
    }
    func revoke(calendar: CalendarFolder) async throws {
        let defaults = UserDefaults.standard
        guard let name = defaults.string(forKey: "share.\(calendar.id.uuidString)") else { return }
        let id = CKRecord.ID(recordName: name, zoneID: CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName))
        _ = try await container.privateCloudDatabase.deleteRecord(withID: id)
        defaults.removeObject(forKey: "share.\(calendar.id.uuidString)")
        defaults.removeObject(forKey: "ownerShare.\(calendar.id.uuidString).changeTag")
        defaults.removeObject(forKey: "ownerShare.\(calendar.id.uuidString).downloadedAt")
        status = "已撤销此日历的所有访问权限"
    }
    func accept(metadata: CKShare.Metadata) async {
        do { _ = try await container.accept(metadata); status = "已接受共享，点按刷新下载日历"; errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }
    func acceptShareURL(_ url: URL) async throws {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), host == "icloud.com" || host.hasSuffix(".icloud.com") else { throw SharingError.invalidShare }
        let metadata = try await container.shareMetadata(for: url)
        _ = try await container.accept(metadata)
        status = "已接受共享，点按刷新下载日历"
    }
    func refreshSharedCalendars(context: ModelContext) async throws {
        guard try await container.accountStatus() == .available else { throw SharingError.noAccount }
        let defaults = UserDefaults.standard
        var count = 0
        // Owners also fetch edits made by participants before publishing again.
        for calendar in try context.fetch(FetchDescriptor<CalendarFolder>()) where defaults.string(forKey: "share.\(calendar.id.uuidString)") != nil {
            let recordID = CKRecord.ID(recordName: calendar.id.uuidString, zoneID: CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName))
            do {
                let record = try await container.privateCloudDatabase.record(for: recordID)
                count += try apply(record, to: calendar, key: "ownerShare.\(calendar.id.uuidString)", context: context)
            } catch let error as CKError where error.code == .unknownItem {
                defaults.removeObject(forKey: "share.\(calendar.id.uuidString)")
            }
        }
        let database = container.sharedCloudDatabase
        let zones = try await database.allRecordZones()
        for zone in zones {
            for record in try await records(in: zone.zoneID, database: database) {
                guard record["ics"] is String, let name = record["name"] as? String else { continue }
                let key = "receivedShare.\(zone.zoneID.ownerName).\(record.recordID.recordName)"
                let calendars = try context.fetch(FetchDescriptor<CalendarFolder>())
                let storedID = defaults.string(forKey: key).flatMap(UUID.init(uuidString:))
                let calendar: CalendarFolder
                if let stored = calendars.first(where: { $0.id == storedID }) { calendar = stored }
                else { calendar = CalendarFolder(name: "共享 · \(name)", colorHex: record["color"] as? String ?? "A58BFF", symbol: "person.2"); context.insert(calendar); defaults.set(calendar.id.uuidString, forKey: key); defaults.removeObject(forKey: key + ".changeTag") }
                count += try apply(record, to: calendar, key: key, context: context)
            }
        }
        try context.save(); WidgetBridge.update(context: context); await NotificationService.shared.reschedule(context: context); status = "已刷新共享日历，导入 \(count) 项更新"
    }
    func publishSharedCalendarEdits(context: ModelContext) async throws {
        guard try await container.accountStatus() == .available else { throw SharingError.noAccount }
        let database = container.sharedCloudDatabase
        let zones = try await database.allRecordZones()
        let events = try context.fetch(FetchDescriptor<CalendarEvent>())
        var count = 0
        var readOnlyCount = 0
        for zone in zones {
            for record in try await records(in: zone.zoneID, database: database) {
                let key = "receivedShare.\(zone.zoneID.ownerName).\(record.recordID.recordName)"
                guard let storedID = UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:)) else { continue }
                if let reference = record.share, let share = try await database.record(for: reference.recordID) as? CKShare, share.currentUserParticipant?.permission != .readWrite { readOnlyCount += 1; continue }
                guard UserDefaults.standard.string(forKey: key + ".changeTag") == record.recordChangeTag else { throw SharingError.needsRefresh }
                let ics = Self.shareableICS(events.filter { $0.calendarID == storedID && $0.deletedAt == nil }, namespace: key)
                guard ics.utf8.count < 800_000 else { throw SharingError.tooLarge }
                record["ics"] = ics as CKRecordValue
                record["modifiedAt"] = Date() as CKRecordValue
                let modification = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
                for (_, result) in modification.saveResults { let saved = try result.get(); Self.remember(saved, key: key) }
                Self.normalizeIdentifiers(events.filter { $0.calendarID == storedID }, namespace: key)
                try context.save(); count += 1
            }
        }
        status = count > 0 ? "已向共享日历发布 \(count) 项更新" : "没有可发布的共享日历"
        if readOnlyCount > 0 { status += " · 已跳过 \(readOnlyCount) 个只读日历" }
    }
    private func apply(_ record: CKRecord, to calendar: CalendarFolder, key: String, context: ModelContext) throws -> Int {
        let defaults = UserDefaults.standard
        if let known = defaults.string(forKey: key + ".changeTag"), known == record.recordChangeTag { return 0 }
        guard let ics = record["ics"] as? String else { return 0 }
        let prior = try context.fetch(FetchDescriptor<CalendarEvent>()).filter { $0.calendarID == calendar.id }
        let lastDownload = defaults.object(forKey: key + ".downloadedAt") as? Date
        let changed = prior.contains { $0.updatedAt > (lastDownload ?? .distantPast) }
        if changed, !prior.isEmpty {
            let conflict = CalendarFolder(name: "冲突副本 · \(calendar.name)", colorHex: "FFB547", symbol: "exclamationmark.arrow.triangle.2.circlepath")
            context.insert(conflict)
            var copies: [UUID: CalendarEvent] = [:]
            for event in prior where event.deletedAt == nil {
                let copy = DataStore.duplicate(event: event, on: event.startAt, context: context)
                copy.calendarID = conflict.id; copy.status = event.status; copy.linkedTaskID = event.linkedTaskID; copy.linkedHabitID = event.linkedHabitID
                copy.recurrence = event.recurrence; copy.recurrenceInterval = event.recurrenceInterval; copy.recurrenceWeekdays = event.recurrenceWeekdays; copy.recurrenceMonthOrdinal = event.recurrenceMonthOrdinal; copy.recurrenceEnd = event.recurrenceEnd; copy.recurrenceCount = event.recurrenceCount; copy.excludedDates = event.excludedDates
                copies[event.id] = copy
            }
            for event in prior { if let seriesID = event.seriesID { copies[event.id]?.seriesID = copies[seriesID]?.id } }
            context.insert(AppNotice(title: "共享版本冲突已保留", body: "本机未发布的修改已保存在「\(conflict.name)」，远端版本载入原共享日历。请比较后决定保留哪些安排。", kind: "sync"))
        }
        Self.normalizeIdentifiers(prior, namespace: key)
        let count = try ICSService.importEvents(from: ics, into: context, namespace: key, calendarID: calendar.id, replaceMissing: true)
        Self.remember(record, key: key)
        return count
    }
    private static func remember(_ record: CKRecord, key: String) {
        UserDefaults.standard.set(record.recordChangeTag, forKey: key + ".changeTag")
        UserDefaults.standard.set(Date(), forKey: key + ".downloadedAt")
    }
    private static func normalizeIdentifiers(_ events: [CalendarEvent], namespace: String) {
        let prefix = namespace + ":"
        for event in events {
            if event.privacy == "私密" || event.privacy == "private" {
                if event.externalID.hasPrefix(prefix) { event.externalID = String(event.externalID.dropFirst(prefix.count)) }
            } else if !event.externalID.hasPrefix(prefix) {
                event.externalID = prefix + (event.externalID.isEmpty ? event.id.uuidString + "@shixu.local" : event.externalID)
            }
        }
    }
    private func records(in zoneID: CKRecordZone.ID, database: CKDatabase) async throws -> [CKRecord] {
        var result = try await database.records(
            matching: CKQuery(recordType: "ShixuCalendar", predicate: NSPredicate(value: true)),
            inZoneWith: zoneID,
            desiredKeys: nil,
            resultsLimit: CKQueryOperation.maximumResults
        )
        var records: [CKRecord] = []
        while true {
            for (_, match) in result.matchResults { records.append(try match.get()) }
            guard let cursor = result.queryCursor else { break }
            result = try await database.records(
                continuingMatchFrom: cursor,
                desiredKeys: nil,
                resultsLimit: CKQueryOperation.maximumResults
            )
        }
        return records
    }
    static func shareableICS(_ events: [CalendarEvent], namespace: String) -> String {
        let visible = events.filter { $0.privacy != "私密" && $0.privacy != "private" }
        return ICSService.export(events: visible.map { event in
            let busy = event.privacy == "仅忙闲" || event.privacy == "仅显示忙闲" || event.privacy == "busy"
            let copy = CalendarEvent(title: busy ? "忙碌" : event.title, startAt: event.startAt, endAt: event.endAt, colorHex: event.colorHex)
            let prefix = namespace + ":"
            copy.id = event.id; copy.externalID = event.externalID.hasPrefix(prefix) ? String(event.externalID.dropFirst(prefix.count)) : event.externalID; copy.status = event.status; copy.isAllDay = event.isAllDay; copy.timeZoneID = event.timeZoneID
            copy.notes = busy ? "" : event.notes; copy.location = busy ? "" : event.location; copy.participants = busy ? "" : event.participants; copy.tags = busy ? "" : event.tags; copy.category = busy ? "" : event.category; copy.symbol = busy ? "calendar" : event.symbol; copy.availability = event.availability; copy.privacy = "默认"; copy.updatedAt = event.updatedAt; copy.createdAt = event.createdAt; copy.reminderMinutes = event.reminderMinutes
            copy.recurrence = event.recurrence; copy.recurrenceInterval = event.recurrenceInterval; copy.recurrenceWeekdays = event.recurrenceWeekdays; copy.recurrenceMonthOrdinal = event.recurrenceMonthOrdinal; copy.recurrenceEnd = event.recurrenceEnd; copy.recurrenceCount = event.recurrenceCount; copy.excludedDates = event.excludedDates
            return copy
        })
    }
    enum SharingError: LocalizedError {
        case noAccount, invalidShare, needsRefresh, tooLarge
        var errorDescription: String? { switch self { case .noAccount: return "请先在系统设置登录 iCloud，并在 Xcode 中配置 CloudKit 能力。"; case .invalidShare: return "共享记录无法识别，请检查 iCloud 邀请链接。"; case .needsRefresh: return "共享已有更新，请先点按「刷新共享日历」。本机未发布的修改将保存到冲突副本，再由你比较处理。"; case .tooLarge: return "此日历内容超过共享容量，请拆分为多个日历后再共享。附件请单独发送。" } }
    }
}

struct CloudSharingSheet: UIViewControllerRepresentable {
    let prepared: PreparedCalendarShare
    var onError: (Error) -> Void = { _ in }
    func makeCoordinator() -> Coordinator { Coordinator(onError: onError) }
    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: prepared.share, container: prepared.container)
        controller.availablePermissions = [.allowPrivate, .allowReadOnly, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ uiViewController: UICloudSharingController, context: Context) {}
    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let onError: (Error) -> Void
        init(onError: @escaping (Error) -> Void) { self.onError = onError }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) { onError(error) }
        func itemTitle(for csc: UICloudSharingController) -> String? { "时序共享日历" }
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
