import Foundation
import SwiftData

/// Versioned, human-readable backup. Values are encoded as strings so future fields can be ignored safely.
enum DataBackup {
    struct Archive: Codable { var format = "shixu-calendar"; var version = 1; var createdAt = Date(); var records: [Record]; var attachments: [String: Data] = [:] }
    struct Record: Codable {
        var entity: String; var id: UUID; var fields: [String: String]
        func text(_ key: String, _ fallback: String = "") -> String { fields[key] ?? fallback }
        func date(_ key: String, _ fallback: Date = Date()) -> Date { optionalDate(key) ?? fallback }
        func optionalDate(_ key: String) -> Date? { fields[key].flatMap(Double.init).map(Date.init(timeIntervalSince1970:)) }
        func uuid(_ key: String) -> UUID? { fields[key].flatMap(UUID.init(uuidString:)) }
        func int(_ key: String, _ fallback: Int = 0) -> Int { fields[key].flatMap(Int.init) ?? fallback }
        func double(_ key: String, _ fallback: Double = 0) -> Double { fields[key].flatMap(Double.init) ?? fallback }
        func bool(_ key: String) -> Bool { fields[key] == "true" }
        func array<T: Decodable>(_ key: String, _ type: T.Type) -> [T] { guard let data = fields[key]?.data(using: .utf8), let value = try? JSONDecoder().decode([T].self, from: data) else { return [] }; return value }
    }
    struct Builder {
        var values: [String: String] = [:]
        mutating func set(_ key: String, _ value: String) { values[key] = value }
        mutating func set(_ key: String, _ value: Bool) { values[key] = String(value) }
        mutating func set(_ key: String, _ value: Int) { values[key] = String(value) }
        mutating func set(_ key: String, _ value: Double) { values[key] = String(value) }
        mutating func set(_ key: String, _ value: Date?) { values[key] = value.map { String($0.timeIntervalSince1970) } }
        mutating func set(_ key: String, _ value: UUID?) { values[key] = value?.uuidString }
        mutating func array<T: Encodable>(_ key: String, _ value: [T]) { if let data = try? JSONEncoder().encode(value) { values[key] = String(data: data, encoding: .utf8) } }
        func record(_ entity: String, _ id: UUID) -> Record { Record(entity: entity, id: id, fields: values) }
    }
    @MainActor static func export(context: ModelContext) throws -> Data {
        var records: [Record] = []
        var attachments: [String: Data] = [:]
        func collectAttachments(_ paths: [String]) {
            for path in paths {
                if let url = attachmentURL(path), let data = try? Data(contentsOf: url), data.count <= 20_000_000 { attachments[url.lastPathComponent] = data }
            }
        }
        for m in try context.fetch(FetchDescriptor<CalendarFolder>()) {
            var b = Builder(); b.set("name", m.name); b.set("colorHex", m.colorHex); b.set("symbol", m.symbol); b.set("isVisible", m.isVisible); b.set("isDefault", m.isDefault); b.set("privacy", m.privacy); b.set("defaultReminder", m.defaultReminder); b.set("subscriptionURL", m.subscriptionURL); b.set("lastSubscriptionSync", m.lastSubscriptionSync); b.set("createdAt", m.createdAt); b.set("updatedAt", m.updatedAt); records.append(b.record("calendar", m.id))
        }
        for m in try context.fetch(FetchDescriptor<CalendarEvent>()) {
            var b = Builder(); b.set("calendarID", m.calendarID); b.set("title", m.title); b.set("notes", m.notes); b.set("startAt", m.startAt); b.set("endAt", m.endAt); b.set("isAllDay", m.isAllDay); b.set("timeZoneID", m.timeZoneID); b.set("location", m.location); b.set("category", m.category); b.set("colorHex", m.colorHex); b.set("symbol", m.symbol); b.set("recurrence", m.recurrence); b.set("recurrenceInterval", m.recurrenceInterval); b.array("recurrenceWeekdays", m.recurrenceWeekdays); b.set("recurrenceMonthOrdinal", m.recurrenceMonthOrdinal); b.set("recurrenceEnd", m.recurrenceEnd); b.set("recurrenceCount", m.recurrenceCount); b.array("excludedDates", m.excludedDates); b.array("reminderMinutes", m.reminderMinutes); b.set("participants", m.participants); b.set("tags", m.tags); b.array("attachmentPaths", m.attachmentPaths); b.set("availability", m.availability); b.set("privacy", m.privacy); b.set("status", m.status); b.set("linkedTaskID", m.linkedTaskID); b.set("linkedHabitID", m.linkedHabitID); b.set("seriesID", m.seriesID); b.set("externalID", m.externalID); b.set("createdAt", m.createdAt); b.set("updatedAt", m.updatedAt); b.set("deletedAt", m.deletedAt); records.append(b.record("event", m.id))
            collectAttachments(m.attachmentPaths)
        }
        for m in try context.fetch(FetchDescriptor<TaskList>()) { var b = Builder(); b.set("name", m.name); b.set("colorHex", m.colorHex); b.set("sortOrder", m.sortOrder); b.set("isArchived", m.isArchived); b.set("createdAt", m.createdAt); records.append(b.record("list", m.id)) }
        for m in try context.fetch(FetchDescriptor<TodoItem>()) {
            var b = Builder(); b.set("listID", m.listID); b.set("parentID", m.parentID); b.set("goalID", m.goalID); b.set("title", m.title); b.set("notes", m.notes); b.array("attachmentPaths", m.attachmentPaths); b.set("dueAt", m.dueAt); b.set("priority", m.priority); b.set("status", m.status); b.set("tags", m.tags); b.set("estimatedMinutes", m.estimatedMinutes); b.set("actualMinutes", m.actualMinutes); b.set("reminderMinutes", m.reminderMinutes); b.set("recurrence", m.recurrence); b.set("recurrenceOriginID", m.recurrenceOriginID); b.set("sortOrder", m.sortOrder); b.set("completedAt", m.completedAt); b.set("createdAt", m.createdAt); b.set("updatedAt", m.updatedAt); b.set("deletedAt", m.deletedAt); records.append(b.record("task", m.id)); collectAttachments(m.attachmentPaths)
        }
        for m in try context.fetch(FetchDescriptor<Habit>()) { var b = Builder(); b.set("title", m.title); b.set("symbol", m.symbol); b.set("colorHex", m.colorHex); b.array("weekdays", m.weekdays); b.set("frequency", m.frequency); b.set("weeklyTarget", m.weeklyTarget); b.set("targetValue", m.targetValue); b.set("unit", m.unit); b.set("reminderHour", m.reminderHour); b.set("reminderMinute", m.reminderMinute); b.set("reminderEnabled", m.reminderEnabled); b.set("isPaused", m.isPaused); b.array("pausedIntervals", m.pausedIntervals); b.set("pausedAt", m.pausedAt); b.set("isArchived", m.isArchived); b.set("createdAt", m.createdAt); records.append(b.record("habit", m.id)) }
        for m in try context.fetch(FetchDescriptor<HabitEntry>()) { var b = Builder(); b.set("habitID", m.habitID); b.set("date", m.date); b.set("value", m.value); b.set("note", m.note); records.append(b.record("habitEntry", m.id)) }
        for m in try context.fetch(FetchDescriptor<Goal>()) { var b = Builder(); b.set("title", m.title); b.set("notes", m.notes); b.array("attachmentPaths", m.attachmentPaths); b.set("colorHex", m.colorHex); b.set("startAt", m.startAt); b.set("dueAt", m.dueAt); b.set("progress", m.progress); b.set("status", m.status); b.set("isProject", m.isProject); b.set("owner", m.owner); b.set("review", m.review); b.set("createdAt", m.createdAt); records.append(b.record("goal", m.id)); collectAttachments(m.attachmentPaths) }
        for m in try context.fetch(FetchDescriptor<Milestone>()) { var b = Builder(); b.set("goalID", m.goalID); b.set("title", m.title); b.set("dueAt", m.dueAt); b.set("isCompleted", m.isCompleted); records.append(b.record("milestone", m.id)) }
        for m in try context.fetch(FetchDescriptor<FocusSession>()) { var b = Builder(); b.set("taskID", m.taskID); b.set("startAt", m.startAt); b.set("endAt", m.endAt); b.set("durationMinutes", m.durationMinutes); b.set("kind", m.kind); records.append(b.record("focus", m.id)) }
        for m in try context.fetch(FetchDescriptor<ImportantDate>()) { var b = Builder(); b.set("title", m.title); b.set("date", m.date); b.set("symbol", m.symbol); b.set("colorHex", m.colorHex); b.set("repeatsYearly", m.repeatsYearly); b.set("isLunar", m.isLunar); b.set("reminderDays", m.reminderDays); b.set("isPrivate", m.isPrivate); records.append(b.record("importantDate", m.id)) }
        for m in try context.fetch(FetchDescriptor<AppNotice>()) { var b = Builder(); b.set("title", m.title); b.set("body", m.body); b.set("date", m.date); b.set("isRead", m.isRead); b.set("relatedID", m.relatedID); b.set("kind", m.kind); records.append(b.record("notice", m.id)) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(Archive(records: records, attachments: attachments))
        guard data.count < 250_000_000 else { throw BackupError.tooLarge }
        return data
    }
    @MainActor static func restore(data: Data, into context: ModelContext, replace: Bool = false) throws -> Int {
        guard data.count < 250_000_000 else { throw BackupError.tooLarge }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(Archive.self, from: data)
        guard archive.format == "shixu-calendar", archive.version == 1, archive.records.count < 100_000 else { throw BackupError.invalid }
        try validate(archive)
        var existing: Set<UUID> = []
        if !replace { existing = Set(try allIDs(context: context)) }
        let importedRecords = archive.records.filter { !existing.contains($0.id) }
        let referencedFiles = Set(importedRecords.filter { ["event", "task", "goal"].contains($0.entity) }.flatMap { $0.array("attachmentPaths", String.self) }.map { URL(fileURLWithPath: $0).lastPathComponent })
        var fileMap: [String: String] = [:]
        var createdFiles: [URL] = []
        var committed = false
        defer { if !committed { context.rollback(); for url in createdFiles { try? FileManager.default.removeItem(at: url) } } }
        // Restore into fresh file names so merging never overwrites an attachment
        // referenced by a record that the user chose to keep.
        for filename in referencedFiles {
            guard let contents = archive.attachments[filename], let url = attachmentURL(UUID().uuidString + "-" + AttachmentStore.name(for: filename)) else { continue }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: url, options: .atomic); createdFiles.append(url); fileMap[filename] = url.path
        }
        if replace { try clearModels(context: context) }
        var count = 0
        for r in archive.records where !existing.contains(r.id) {
            switch r.entity {
            case "calendar": let m = CalendarFolder(name: r.text("name"), colorHex: r.text("colorHex")); m.id = r.id; m.symbol = r.text("symbol", "calendar"); m.isVisible = r.bool("isVisible"); m.isDefault = r.bool("isDefault"); m.privacy = r.text("privacy", "private"); m.defaultReminder = r.int("defaultReminder", 15); m.subscriptionURL = r.text("subscriptionURL"); m.lastSubscriptionSync = r.optionalDate("lastSubscriptionSync"); m.createdAt = r.date("createdAt"); m.updatedAt = r.date("updatedAt"); context.insert(m)
            case "event":
                let m = CalendarEvent(title: r.text("title"), startAt: r.date("startAt"), endAt: r.date("endAt")); m.id = r.id; m.calendarID = r.uuid("calendarID"); m.notes = r.text("notes"); m.isAllDay = r.bool("isAllDay"); m.timeZoneID = r.text("timeZoneID", TimeZone.current.identifier); m.location = r.text("location"); m.category = r.text("category"); m.colorHex = r.text("colorHex", "3978FF"); m.symbol = r.text("symbol", "calendar"); m.recurrence = r.text("recurrence", "none"); m.recurrenceInterval = max(1, r.int("recurrenceInterval", 1)); m.recurrenceWeekdays = r.array("recurrenceWeekdays", Int.self); m.recurrenceMonthOrdinal = r.int("recurrenceMonthOrdinal"); m.recurrenceEnd = r.optionalDate("recurrenceEnd"); m.recurrenceCount = r.int("recurrenceCount"); m.excludedDates = r.array("excludedDates", Date.self); m.reminderMinutes = r.array("reminderMinutes", Int.self); m.participants = r.text("participants"); m.tags = r.text("tags"); m.attachmentPaths = restoredPaths(r, attachments: fileMap); m.availability = r.text("availability", "忙碌"); m.privacy = r.text("privacy", "私密"); m.status = r.text("status", "scheduled"); m.linkedTaskID = r.uuid("linkedTaskID"); m.linkedHabitID = r.uuid("linkedHabitID"); m.seriesID = r.uuid("seriesID"); m.externalID = r.text("externalID"); m.createdAt = r.date("createdAt"); m.updatedAt = r.date("updatedAt"); m.deletedAt = r.optionalDate("deletedAt"); context.insert(m)
            case "list": let m = TaskList(name: r.text("name"), colorHex: r.text("colorHex")); m.id = r.id; m.sortOrder = r.int("sortOrder"); m.isArchived = r.bool("isArchived"); m.createdAt = r.date("createdAt"); context.insert(m)
            case "task":
                let m = TodoItem(title: r.text("title")); m.id = r.id; m.listID = r.uuid("listID"); m.parentID = r.uuid("parentID"); m.goalID = r.uuid("goalID"); m.notes = r.text("notes"); m.attachmentPaths = restoredPaths(r, attachments: fileMap); m.dueAt = r.optionalDate("dueAt"); m.priority = r.int("priority", 1); m.status = r.text("status", "pending"); m.tags = r.text("tags"); m.estimatedMinutes = r.int("estimatedMinutes", 25); m.actualMinutes = r.int("actualMinutes"); m.reminderMinutes = r.int("reminderMinutes", 15); m.recurrence = r.text("recurrence", "none"); m.recurrenceOriginID = r.uuid("recurrenceOriginID"); m.sortOrder = r.int("sortOrder"); m.completedAt = r.optionalDate("completedAt"); m.createdAt = r.date("createdAt"); m.updatedAt = r.date("updatedAt"); m.deletedAt = r.optionalDate("deletedAt"); context.insert(m)
            case "habit": let m = Habit(title: r.text("title")); m.id = r.id; m.symbol = r.text("symbol", "drop.fill"); m.colorHex = r.text("colorHex", "55CBB3"); m.weekdays = r.array("weekdays", Int.self); m.frequency = r.text("frequency", "daily"); m.weeklyTarget = r.int("weeklyTarget", 3); m.targetValue = r.double("targetValue", 1); m.unit = r.text("unit", "次"); m.reminderHour = r.int("reminderHour", 20); m.reminderMinute = r.int("reminderMinute"); m.reminderEnabled = r.bool("reminderEnabled"); m.isPaused = r.bool("isPaused"); m.pausedIntervals = r.array("pausedIntervals", Date.self); m.pausedAt = r.optionalDate("pausedAt"); m.isArchived = r.bool("isArchived"); m.createdAt = r.date("createdAt"); context.insert(m)
            case "habitEntry": let m = HabitEntry(habitID: r.uuid("habitID") ?? UUID(), date: r.date("date"), value: r.double("value")); m.id = r.id; m.note = r.text("note"); context.insert(m)
            case "goal": let m = Goal(title: r.text("title"), dueAt: r.date("dueAt")); m.id = r.id; m.notes = r.text("notes"); m.attachmentPaths = restoredPaths(r, attachments: fileMap); m.colorHex = r.text("colorHex", "A58BFF"); m.startAt = r.date("startAt"); m.progress = r.double("progress"); m.status = r.text("status", "active"); m.isProject = r.bool("isProject"); m.owner = r.text("owner", "我"); m.review = r.text("review"); m.createdAt = r.date("createdAt"); context.insert(m)
            case "milestone": let m = Milestone(goalID: r.uuid("goalID") ?? UUID(), title: r.text("title"), dueAt: r.date("dueAt")); m.id = r.id; m.isCompleted = r.bool("isCompleted"); context.insert(m)
            case "focus": let m = FocusSession(startAt: r.date("startAt"), endAt: r.date("endAt"), taskID: r.uuid("taskID"), kind: r.text("kind", "focus")); m.id = r.id; m.durationMinutes = r.double("durationMinutes"); context.insert(m)
            case "importantDate": let m = ImportantDate(title: r.text("title"), date: r.date("date")); m.id = r.id; m.symbol = r.text("symbol", "gift.fill"); m.colorHex = r.text("colorHex", "FF9DB7"); m.repeatsYearly = r.bool("repeatsYearly"); m.isLunar = r.bool("isLunar"); m.reminderDays = r.int("reminderDays", 1); m.isPrivate = r.bool("isPrivate"); context.insert(m)
            case "notice": let m = AppNotice(title: r.text("title"), body: r.text("body"), date: r.date("date"), relatedID: r.uuid("relatedID"), kind: r.text("kind", "event")); m.id = r.id; m.isRead = r.bool("isRead"); context.insert(m)
            default: continue
            }
            existing.insert(r.id); count += 1
        }
        try context.save(); committed = true; WidgetBridge.update(context: context); return count
    }
    @MainActor static func csvTasks(context: ModelContext) throws -> String {
        let tasks = try context.fetch(FetchDescriptor<TodoItem>(predicate: #Predicate { $0.deletedAt == nil }))
        func quoted(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return "ID,标题,备注,截止日期,优先级,状态,预计分钟,实际分钟\r\n" + tasks.map { [ $0.id.uuidString, $0.title, $0.notes, $0.dueAt?.ISO8601Format() ?? "", String($0.priority), $0.status, String($0.estimatedMinutes), String($0.actualMinutes) ].map(quoted).joined(separator: ",") }.joined(separator: "\r\n")
    }
    @MainActor static func deleteAll(context: ModelContext) throws {
        do { try clearModels(context: context); try context.save() }
        catch { context.rollback(); throw error }
        FocusTimerState.shared.reset(nextPhase: "focus", minutes: AppSettings.shared.focusMinutes)
        if let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("Attachments", isDirectory: true), FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }
    @MainActor private static func clearModels(context: ModelContext) throws {
        for value in try context.fetch(FetchDescriptor<CalendarEvent>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<CalendarFolder>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<TaskList>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<TodoItem>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<Habit>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<HabitEntry>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<Goal>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<Milestone>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<FocusSession>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<ImportantDate>()) { context.delete(value) }
        for value in try context.fetch(FetchDescriptor<AppNotice>()) { context.delete(value) }
    }
    @MainActor private static func allIDs(context: ModelContext) throws -> [UUID] {
        var ids: [UUID] = []
        ids += try context.fetch(FetchDescriptor<CalendarFolder>()).map(\.id); ids += try context.fetch(FetchDescriptor<CalendarEvent>()).map(\.id); ids += try context.fetch(FetchDescriptor<TaskList>()).map(\.id); ids += try context.fetch(FetchDescriptor<TodoItem>()).map(\.id); ids += try context.fetch(FetchDescriptor<Habit>()).map(\.id); ids += try context.fetch(FetchDescriptor<HabitEntry>()).map(\.id); ids += try context.fetch(FetchDescriptor<Goal>()).map(\.id); ids += try context.fetch(FetchDescriptor<Milestone>()).map(\.id); ids += try context.fetch(FetchDescriptor<FocusSession>()).map(\.id); ids += try context.fetch(FetchDescriptor<ImportantDate>()).map(\.id); ids += try context.fetch(FetchDescriptor<AppNotice>()).map(\.id); return ids
    }
    private static func restoredPaths(_ record: Record, attachments: [String: String]) -> [String] {
        record.array("attachmentPaths", String.self).compactMap { path in
            let filename = URL(fileURLWithPath: path).lastPathComponent
            return attachments[filename]
        }
    }
    private static func attachmentURL(_ path: String) -> URL? {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let file = URL(fileURLWithPath: path).lastPathComponent
        return documents.appendingPathComponent("Attachments", isDirectory: true).appendingPathComponent(file)
    }
    private static func validate(_ archive: Archive) throws {
        for (filename, data) in archive.attachments {
            guard !filename.isEmpty, filename == URL(fileURLWithPath: filename).lastPathComponent, !filename.contains(".."), !filename.contains("/"), !filename.contains("\\"), data.count <= 20_000_000 else { throw BackupError.invalid }
        }
        var seen: Set<UUID> = []
        let dates = ["startAt", "endAt", "dueAt", "date", "createdAt", "updatedAt", "deletedAt", "completedAt", "recurrenceEnd", "pausedAt", "lastSubscriptionSync"]
        for record in archive.records {
            guard seen.insert(record.id).inserted else { throw BackupError.invalid }
            for key in dates {
                if let value = record.fields[key] { guard let number = Double(value), number.isFinite, abs(number) < 1e12 else { throw BackupError.invalid } }
            }
            if record.entity == "event" {
                guard let start = record.optionalDate("startAt"), let end = record.optionalDate("endAt"), end > start else { throw BackupError.invalid }
            }
            if record.entity == "habit" { guard record.double("targetValue", 1) > 0 else { throw BackupError.invalid } }
            if record.entity == "focus" { guard record.double("durationMinutes") >= 0 else { throw BackupError.invalid } }
        }
    }
    enum BackupError: LocalizedError { case invalid, tooLarge; var errorDescription: String? { self == .invalid ? "文件不是兼容的时序备份" : "备份文件过大" } }
}
