import SwiftUI

struct WelcomeView: View {
    var finish: () -> Void
    @EnvironmentObject private var settings: AppSettings
    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image("BrandIcon").resizable().frame(width: 90, height: 90).clipShape(RoundedRectangle(cornerRadius: 24)).shadow(color: Palette.purple.opacity(0.24), radius: 15, y: 7)
            VStack(spacing: 10) { Text("时序 Calendar").font(.system(size: 29, weight: .bold)); Text("记录每一个重要时刻，\n让生活更有条理。").font(.system(size: 16)).foregroundStyle(Palette.muted).multilineTextAlignment(.center).lineSpacing(6) }
            VStack(alignment: .leading, spacing: 20) {
                intro("calendar", title: "日历、日程与待办", description: "用喜欢的视图，安排工作和生活。", color: Palette.blue)
                intro("leaf", title: "为成长留一点时间", description: "习惯、目标与专注，记录每一步。", color: Palette.green)
                intro("lock.shield", title: "数据，始终由你掌握", description: "离线可用。通知、定位和云端功能按需授权。", color: Palette.purple)
            }.appCard(padding: 22)
            Text("首次使用会加入可编辑和删除的示例日程、待办与习惯，方便体验原型中的界面。").font(.system(size: 11)).foregroundStyle(Palette.muted).multilineTextAlignment(.center).padding(.horizontal, 8)
            Spacer()
            PrimaryButton(title: "开启有序的一天", action: finish)
        }.padding(26).padding(.bottom, 12).pageBackground().interactiveDismissDisabled()
    }
    private func intro(_ symbol: String, title: String, description: String, color: Color) -> some View { HStack(spacing: 15) { Image(systemName: symbol).font(.system(size: 23)).foregroundStyle(color).frame(width: 31); VStack(alignment: .leading, spacing: 5) { Text(title).font(.system(size: 14, weight: .semibold)); Text(description).font(.system(size: 11)).foregroundStyle(Palette.muted) } } }
}
