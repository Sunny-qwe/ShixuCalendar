import SwiftUI
import SwiftData
import Contacts

struct ContactBirthday: Identifiable {
    var id: String
    var name: String
    var month: Int
    var day: Int
}

@MainActor final class ContactBirthdayService: ObservableObject {
    @Published var contacts: [ContactBirthday] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    private let store = CNContactStore()
    func requestAndLoad() async {
        isLoading = true; errorMessage = nil
        defer { isLoading = false }
        do {
            guard try await store.requestAccess(for: .contacts) else { errorMessage = "未授权读取联系人，可在系统设置中开启。你仍可手动添加生日。"; return }
            let keys: [CNKeyDescriptor] = [CNContactIdentifierKey as CNKeyDescriptor, CNContactBirthdayKey as CNKeyDescriptor, CNContactFormatter.descriptorForRequiredKeys(for: .fullName)]
            let request = CNContactFetchRequest(keysToFetch: keys)
            var rows: [ContactBirthday] = []
            try store.enumerateContacts(with: request) { contact, _ in
                guard let birthday = contact.birthday, let month = birthday.month, let day = birthday.day, (1...12).contains(month), (1...31).contains(day) else { return }
                let name = CNContactFormatter.string(from: contact, style: .fullName) ?? "未命名联系人"
                rows.append(ContactBirthday(id: contact.identifier, name: name, month: month, day: day))
            }
            contacts = rows.sorted { $0.month == $1.month ? $0.day < $1.day : $0.month < $1.month }
        } catch { errorMessage = error.localizedDescription }
    }
}

struct ContactBirthdayImportView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query private var existing: [ImportantDate]
    @StateObject private var service = ContactBirthdayService()
    @State private var selected: Set<String> = []
    @State private var message: String?
    @State private var errorMessage: String?
    var body: some View {
        Form {
            Section { Text("仅在你授权后读取联系人姓名和公历生日。你可以逐项选择导入；不会上传联系人，也不会修改通讯录。").font(.footnote).foregroundStyle(.secondary); Button("授权并读取联系人生日") { Task { await service.requestAndLoad() } }; if service.isLoading { ProgressView() } }
            if !service.contacts.isEmpty {
                Section("选择生日（\(selected.count)）") {
                    Button(selected.count == service.contacts.count ? "取消全选" : "全选") { selected = selected.count == service.contacts.count ? [] : Set(service.contacts.map(\.id)) }
                    ForEach(service.contacts) { contact in
                        Toggle(isOn: Binding(get: { selected.contains(contact.id) }, set: { active in if active { selected.insert(contact.id) } else { selected.remove(contact.id) } })) {
                            HStack { Text(contact.name); Spacer(); Text("\(contact.month) 月 \(contact.day) 日").font(.footnote).foregroundStyle(Palette.muted) }
                        }
                    }
                }
                Section { Button("导入选中生日", action: importSelected).disabled(selected.isEmpty) }
            }
            if let message { Section { Label(message, systemImage: "checkmark.circle").foregroundStyle(Palette.green) } }
            if let errorMessage = errorMessage ?? service.errorMessage { Section { ErrorBanner(message: errorMessage); Button("打开系统设置") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } } } }
        }.scrollContentBackground(.hidden).pageBackground().navigationTitle("导入联系人生日").navigationBarTitleDisplayMode(.inline)
    }
    private func importSelected() {
        var calendar = settings.calendar; calendar.timeZone = TimeZone.current
        let year = calendar.component(.year, from: .now)
        var count = 0
        for contact in service.contacts where selected.contains(contact.id) {
            let title = contact.name + "的生日"
            if existing.contains(where: { $0.title == title && calendar.component(.month, from: $0.date) == contact.month && calendar.component(.day, from: $0.date) == contact.day }) { continue }
            // A leap-day birthday is stored in a leap year so yearly UI can clamp
            // February 29 to February 28 only when rendering a non-leap year.
            let storedYear = contact.month == 2 && contact.day == 29 ? 2024 : year
            guard let date = calendar.date(from: DateComponents(year: storedYear, month: contact.month, day: contact.day)) else { continue }
            let item = ImportantDate(title: title, date: date, symbol: "birthday.cake.fill", repeatsYearly: true); item.reminderDays = 1; context.insert(item); count += 1
        }
        do { try context.save(); WidgetBridge.update(context: context); message = "已导入 \(count) 个生日，重复项目已跳过"; selected = []; Task { await NotificationService.shared.reschedule(context: context) } } catch { context.rollback(); errorMessage = error.localizedDescription }
    }
}
