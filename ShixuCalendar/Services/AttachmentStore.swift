import Foundation
import SwiftData

enum AttachmentStore {
    static let maximumCount = 10
    static let maximumBytes = 20_000_000
    static var directory: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Attachments", isDirectory: true) }
    enum AttachmentError: LocalizedError {
        case tooMany, tooLarge, invalidFile
        var errorDescription: String? {
            switch self {
            case .tooMany: return "最多添加 10 个附件。"
            case .tooLarge: return "单个附件不能超过 20 MB。"
            case .invalidFile: return "无法读取此文件，请选择图片或文档。"
            }
        }
    }
    /// Imports atomically: a failure removes every file copied by this call.
    static func importFiles(_ urls: [URL], existingCount: Int) throws -> [String] {
        guard existingCount >= 0, existingCount + urls.count <= maximumCount else { throw AttachmentError.tooMany }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var imported: [String] = []
        do {
            for source in urls {
                let access = source.startAccessingSecurityScopedResource()
                defer { if access { source.stopAccessingSecurityScopedResource() } }
                let attributes = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard attributes.isRegularFile == true else { throw AttachmentError.invalidFile }
                guard let size = attributes.fileSize, size <= maximumBytes else { throw AttachmentError.tooLarge }
                let destination = directory.appendingPathComponent(UUID().uuidString + "-" + source.lastPathComponent)
                do { try manager.copyItem(at: source, to: destination) }
                catch { try? manager.removeItem(at: destination); throw error }
                imported.append(destination.path)
                guard ((try destination.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? Int.max) <= maximumBytes else { throw AttachmentError.tooLarge }
            }
            return imported
        } catch { remove(imported); throw error }
    }
    /// File names also resolve after a backup restore or an iOS container move.
    static func url(for path: String) -> URL? {
        let name = URL(fileURLWithPath: path).lastPathComponent
        guard !name.isEmpty, name != ".", name != ".." else { return nil }
        let candidate = directory.appendingPathComponent(name).standardizedFileURL
        guard candidate.path.hasPrefix(directory.standardizedFileURL.path + "/"), FileManager.default.fileExists(atPath: candidate.path) else { return nil }
        return candidate
    }
    static func name(for path: String) -> String {
        let filename = URL(fileURLWithPath: path).lastPathComponent
        if filename.count > 37, UUID(uuidString: String(filename.prefix(36))) != nil { return String(filename.dropFirst(37)) }
        return filename
    }
    static func remove(_ paths: [String]) {
        for path in paths { if let url = url(for: path) { try? FileManager.default.removeItem(at: url) } }
    }
    @MainActor static func removeIfUnreferenced(_ paths: [String], context: ModelContext) {
        guard let events = try? context.fetch(FetchDescriptor<CalendarEvent>()), let tasks = try? context.fetch(FetchDescriptor<TodoItem>()), let goals = try? context.fetch(FetchDescriptor<Goal>()) else { return }
        let referenced = Set((events.flatMap(\.attachmentPaths) + tasks.flatMap(\.attachmentPaths) + goals.flatMap(\.attachmentPaths)).map { URL(fileURLWithPath: $0).lastPathComponent })
        remove(paths.filter { !referenced.contains(URL(fileURLWithPath: $0).lastPathComponent) })
    }
}
