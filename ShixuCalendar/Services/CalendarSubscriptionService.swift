import Foundation
import SwiftData
import Combine

enum CalendarSubscriptionError: LocalizedError {
    case invalidURL, tooLarge, invalidResponse, http(Int), invalidEncoding, missingCalendar, busy
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "请输入有效的 HTTPS 日历订阅地址。"
        case .tooLarge: return "订阅文件超过 10 MB，已停止下载。"
        case .invalidResponse: return "订阅服务器没有返回有效的日历响应。"
        case .http(let code): return "订阅服务器返回 HTTP \(code)，请检查地址和访问权限。"
        case .invalidEncoding: return "订阅文件不是有效的 UTF-8 日历文件。"
        case .missingCalendar: return "此订阅已被移除，请重新添加。"
        case .busy: return "此订阅正在更新，请稍后再试。"
        }
    }
}

@MainActor final class CalendarSubscriptionService: ObservableObject {
    static let shared = CalendarSubscriptionService()
    @Published private(set) var refreshing: Set<UUID> = []
    @Published private(set) var isAdding = false
    nonisolated static let maximumBytes = 10 * 1024 * 1024

    nonisolated static func validatedURL(_ address: String) throws -> URL {
        guard var components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else { throw CalendarSubscriptionError.invalidURL }
        components.fragment = nil
        guard let url = components.url else { throw CalendarSubscriptionError.invalidURL }
        return url
    }

    static func namespace(for id: UUID) -> String { "subscription:" + id.uuidString }

    @discardableResult func subscribe(name: String, address: String, colorHex: String, context: ModelContext) async throws -> Int {
        guard !isAdding else { throw CalendarSubscriptionError.busy }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw ICSImportError.invalid("请输入订阅名称。") }
        let url = try Self.validatedURL(address)
        isAdding = true
        defer { isAdding = false }
        let text = try await Self.download(url)
        try Task.checkCancellation()
        let folder = CalendarFolder(name: title, colorHex: colorHex, symbol: "globe.asia.australia")
        folder.subscriptionURL = url.absoluteString
        folder.lastSubscriptionSync = .now
        context.insert(folder)
        do {
            let count = try ICSService.importEvents(from: text, into: context, namespace: Self.namespace(for: folder.id), calendarID: folder.id, replaceMissing: true)
            WidgetBridge.update(context: context)
            await NotificationService.shared.reschedule(context: context)
            return count
        } catch { context.rollback(); throw error }
    }

    @discardableResult func refresh(_ folder: CalendarFolder, context: ModelContext) async throws -> Int {
        let id = folder.id
        guard !refreshing.contains(id) else { throw CalendarSubscriptionError.busy }
        guard !folder.subscriptionURL.isEmpty else { throw CalendarSubscriptionError.missingCalendar }
        let address = folder.subscriptionURL
        let url = try Self.validatedURL(address)
        refreshing.insert(id)
        defer { refreshing.remove(id) }
        let text = try await Self.download(url)
        try Task.checkCancellation()
        guard let current = try context.fetch(FetchDescriptor<CalendarFolder>()).first(where: { $0.id == id && $0.subscriptionURL == address }) else { throw CalendarSubscriptionError.missingCalendar }
        do {
            current.lastSubscriptionSync = .now
            current.updatedAt = .now
            let count = try ICSService.importEvents(from: text, into: context, namespace: Self.namespace(for: id), calendarID: id, replaceMissing: true)
            WidgetBridge.update(context: context)
            await NotificationService.shared.reschedule(context: context)
            return count
        } catch { context.rollback(); throw error }
    }

    func remove(_ folder: CalendarFolder, context: ModelContext) throws {
        guard !refreshing.contains(folder.id) else { throw CalendarSubscriptionError.busy }
        let prefix = Self.namespace(for: folder.id) + ":"
        for event in try context.fetch(FetchDescriptor<CalendarEvent>()) where event.calendarID == folder.id {
            if event.externalID.hasPrefix(prefix) { event.deletedAt = .now }
            else { event.calendarID = nil }
            event.updatedAt = .now
        }
        context.delete(folder)
        do { try context.save() } catch { context.rollback(); throw error }
        WidgetBridge.update(context: context)
        Task { await NotificationService.shared.reschedule(context: context) }
    }

    // The async byte stream is read away from the main actor and stopped at the
    // size limit, including when a server omits Content-Length.
    nonisolated private static func download(_ url: URL) async throws -> String {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: HTTPSSubscriptionRedirectDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("text/calendar, text/plain;q=0.9, */*;q=0.5", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse, response.url?.scheme?.lowercased() == "https" else { throw CalendarSubscriptionError.invalidResponse }
        guard (200...299).contains(response.statusCode) else { throw CalendarSubscriptionError.http(response.statusCode) }
        guard response.expectedContentLength <= Int64(maximumBytes) else { throw CalendarSubscriptionError.tooLarge }
        var data = Data()
        if response.expectedContentLength > 0 { data.reserveCapacity(Int(response.expectedContentLength)) }
        for try await byte in bytes {
            guard data.count < maximumBytes else { throw CalendarSubscriptionError.tooLarge }
            data.append(byte)
            if data.count.isMultiple(of: 8192) { try Task.checkCancellation() }
        }
        guard let text = String(data: data, encoding: .utf8) else { throw CalendarSubscriptionError.invalidEncoding }
        return text
    }
}

private final class HTTPSSubscriptionRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url?.scheme?.lowercased() == "https" ? request : nil)
    }
}
