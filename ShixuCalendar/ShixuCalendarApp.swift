import SwiftUI
import SwiftData
import UserNotifications
import CloudKit

@main
struct ShixuCalendarApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var settings = AppSettings.shared
    @State private var container: ModelContainer?
    @State private var launchError: String?

    init() {
        do {
            _container = State(initialValue: try AppSchema.makeContainer())
        } catch {
            _container = State(initialValue: nil)
            _launchError = State(initialValue: error.localizedDescription)
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let container {
                    CalendarHomeView()
                        .modelContainer(container)
                        .environmentObject(settings)
                        .preferredColorScheme(settings.colorScheme)
                        .task { await NotificationService.shared.reschedule(context: container.mainContext); WidgetBridge.update(context: container.mainContext) }
                        .onChange(of: settings.accentHex) { _, _ in WidgetBridge.update(context: container.mainContext) }
                } else {
                    DataRecoveryView(message: launchError ?? "无法打开日历数据。", retry: { recoverStore() }, localMode: { settings.cloudEnabled = false; recoverStore() })
                        .environmentObject(settings)
                }
            }
            .tint(settings.accent)
        }
    }

    private func recoverStore() {
        do {
            container = try AppSchema.makeContainer()
            launchError = nil
        } catch { launchError = error.localizedDescription }
    }
}

struct DataRecoveryView: View {
    let message: String
    let retry: () -> Void
    let localMode: () -> Void
    @EnvironmentObject private var settings: AppSettings
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 46)).foregroundStyle(Palette.blue)
            Text("无法读取日历数据").font(.title3.bold())
            Text(message).font(.caption).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            Button("重试", action: retry).buttonStyle(.borderedProminent)
            if settings.cloudEnabled { Button("关闭 iCloud，以本地模式重试", action: localMode).font(.footnote) }
        }.padding(36).frame(maxWidth: .infinity, maxHeight: .infinity).pageBackground()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = NotificationService.shared
        return true
    }
    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        guard BuildCapabilities.cloudKit else { return }
        Task { await SharingService.shared.accept(metadata: cloudKitShareMetadata) }
    }
}
