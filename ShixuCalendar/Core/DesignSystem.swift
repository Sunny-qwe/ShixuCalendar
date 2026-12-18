import SwiftUI

extension String { var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }

extension AppSettings {
    @MainActor private static var formatterCache: [String: DateFormatter] = [:]
    func calendarText(_ date: Date, format: String) -> String {
        let key = "\(format)|\(calendar.timeZone.identifier)|\(calendar.firstWeekday)"
        let formatter: DateFormatter
        if let cached = Self.formatterCache[key] {
            formatter = cached
        } else {
            let created = DateFormatter()
            created.locale = Locale(identifier: "zh_CN")
            created.timeZone = calendar.timeZone
            created.calendar = calendar
            created.dateFormat = format
            Self.formatterCache[key] = created
            formatter = created
        }
        return formatter.string(from: date)
    }
    func timeText(_ date: Date) -> String { calendarText(date, format: use24Hour ? "HH:mm" : "a h:mm") }
}

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let number = UInt64(clean, radix: 16) ?? 0x3978FF
        self.init(.sRGB, red: Double((number >> 16) & 255) / 255, green: Double((number >> 8) & 255) / 255, blue: Double(number & 255) / 255, opacity: 1)
    }
}

enum Palette {
    static let blue = Color(hex: "3978FF")
    static let purple = Color(hex: "A58BFF")
    static let green = Color(hex: "55CBB3")
    static let orange = Color(hex: "FFB547")
    static let pink = Color(hex: "FF9DB7")
    static let muted = Color(hex: "858BA5")
    static let danger = Color(hex: "E85D75")
    static let colors = ["3978FF", "55CBB3", "FFB547", "FF9DB7", "A58BFF", "A7ABC6"]
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var settings: AppSettings
    var body: some View {
        GeometryReader { viewport in
            ZStack {
                (scheme == .dark ? Color(hex: "111322") : Color(hex: "F5F6FF"))
                if scheme == .light {
                    let colors = ["E5E5FF", "E3EDF9", "E0F0EE", "F7E8ED"]
                    LinearGradient(colors: [Color(hex: colors[min(3, max(0, settings.wallpaper))]).opacity(0.9), .clear, Color(hex: "ECE8FF").opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(["WallpaperLavender", "WallpaperSea", "WallpaperSage", "WallpaperMeadow"][min(3, max(0, settings.wallpaper))])
                        .resizable().scaledToFill()
                        .frame(width: viewport.size.width, height: viewport.size.height)
                        .clipped()
                        .blur(radius: 60 * (1 - min(0.35, max(0, settings.backgroundStrength)) / 0.35))
                        .opacity(min(0.35, max(0, settings.backgroundStrength)))
                } else {
                    LinearGradient(
                        colors: [settings.accent.opacity(0.16), Color.clear, Palette.purple.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }.frame(width: viewport.size.width, height: viewport.size.height).clipped()
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct CardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat
    func body(content: Content) -> some View {
        content.padding(padding).background(scheme == .dark ? Color(hex: "202337") : .white.opacity(0.78), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(scheme == .dark ? 0.03 : 0.55), lineWidth: 0.7))
    }
}
extension View {
    func appCard(padding: CGFloat = 16) -> some View { modifier(CardModifier(padding: padding)) }
    func pageBackground() -> some View { background(AppBackground()) }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 27, weight: .bold)).accessibilityIdentifier("page.title")
                if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(Palette.muted) }
            }
            Spacer()
            trailing
        }.padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 14)
    }
}

struct AddButton: View {
    @EnvironmentObject private var settings: AppSettings
    var action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "plus").font(.system(size: 19, weight: .medium)).foregroundStyle(.white).frame(width: 34, height: 34).background(settings.accent.gradient, in: Circle()).shadow(color: settings.accent.opacity(0.18), radius: 5, y: 2) }.accessibilityLabel("新建").accessibilityIdentifier("page.add")
    }
}

struct PrimaryButton: View {
    let title: String
    var action: () -> Void
    @EnvironmentObject private var settings: AppSettings
    var body: some View {
        Button(action: action) { Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 52).background(settings.accent.gradient, in: RoundedRectangle(cornerRadius: 18)) }.buttonStyle(.plain)
    }
}

struct EmptyState: View {
    var symbol: String = "calendar.badge.checkmark"
    var title: String = "把时间留给美好的事情"
    var message: String = "点击右上角 +，记录下一个重要时刻"
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 35, weight: .light)).foregroundStyle(Palette.purple).padding(.bottom, 4)
            Text(title).font(.system(size: 16, weight: .medium))
            Text(message).font(.system(size: 12)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 35)
    }
}

struct ColorPickerRow: View {
    @Binding var hex: String
    var body: some View {
        HStack(spacing: 12) {
            ForEach(Palette.colors, id: \.self) { color in
                Button { hex = color } label: {
                    Circle().fill(Color(hex: color).gradient).frame(width: 23, height: 23)
                        .padding(4).background(hex == color ? Color(hex: color).opacity(0.22) : .clear, in: Circle())
                        .overlay { if hex == color { Circle().stroke(Color(hex: color).opacity(0.22), lineWidth: 1) } }
                }.buttonStyle(.plain).accessibilityLabel("颜色 \(color)").accessibilityAddTraits(hex == color ? .isSelected : [])
            }
        }
    }
}

struct SectionLabel: View {
    let title: String
    var detail: String? = nil
    var body: some View { HStack { Text(title).font(.system(size: 17, weight: .semibold)); Spacer(); if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(Palette.muted) } }.padding(.vertical, 4) }
}

struct ErrorBanner: View {
    let message: String
    var body: some View { Label(message, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(Palette.danger).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Palette.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 12)) }
}

struct SheetHeader: View {
    let title: String
    var saveTitle: String = "保存"
    var cancel: () -> Void
    var save: () -> Void
    var body: some View {
        HStack { Button("取消", action: cancel); Spacer(); Text(title).font(.headline); Spacer(); Button(saveTitle, action: save).font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 15).padding(.vertical, 8).background(Palette.blue.gradient, in: Capsule()) }.padding(20)
    }
}
