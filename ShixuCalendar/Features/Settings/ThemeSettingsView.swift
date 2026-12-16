import SwiftUI

struct ThemeSettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var tab = 0
    var body: some View {
        ScrollView { VStack(spacing: 23) {
            Picker("外观类别", selection: $tab) { Text("主题").tag(0); Text("背景").tag(1) }.pickerStyle(.segmented)
            VStack(spacing: 17) {
                // Flexible grid columns pin each thumbnail to a quarter of the card
                // width. A plain HStack of scaledToFill images instead sized each
                // thumbnail from its aspect ratio at height 139 (~93pt wide),
                // making the whole page wider than the screen.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4), spacing: 9) { ForEach(0..<4) { index in
                    Button { settings.wallpaper = index; if tab == 0 { settings.accentHex = ["3978FF", "A58BFF", "55CBB3", "FF9DB7"][index] } } label: {
                        Color.clear.frame(maxWidth: .infinity).frame(height: 139)
                            .overlay { Image(["WallpaperLavender", "WallpaperSea", "WallpaperSage", "WallpaperMeadow"][index]).resizable().scaledToFill() }
                            .clipped().clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(settings.wallpaper == index ? settings.accent : .clear, lineWidth: 2.5))
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).accessibilityLabel(["紫色山峦", "海上日出", "青绿远山", "花野晨光"][index]).accessibilityAddTraits(settings.wallpaper == index ? .isSelected : [])
                } }
                ColorPickerRow(hex: $settings.accentHex)
                if tab == 1 { VStack(spacing: 8) { HStack { Text("背景清晰度"); Spacer(); Text("\(Int((settings.backgroundStrength / 0.35 * 100).rounded()))%").monospacedDigit() }.font(.caption).foregroundStyle(Palette.muted); Slider(value: $settings.backgroundStrength, in: 0...0.35).accessibilityLabel("背景图片清晰度") } }
                Text(tab == 0 ? "选择你的心情色彩" : "背景配色会应用到日历与设置页面").font(.caption).foregroundStyle(Palette.muted)
            }.frame(maxWidth: .infinity).appCard()
            VStack(spacing: 0) {
                Toggle("深色模式", isOn: Binding(get: { settings.appearance == "dark" }, set: { settings.appearance = $0 ? "dark" : "light" })).padding(18)
                Divider().padding(.horizontal, 18)
                Toggle("跟随系统", isOn: Binding(get: { settings.appearance == "system" }, set: { settings.appearance = $0 ? "system" : "light" })).padding(18)
            }.frame(maxWidth: .infinity).appCard(padding: 0)
            VStack(alignment: .leading, spacing: 13) { Text("预览").font(.headline); HStack { Image(systemName: "calendar").foregroundStyle(settings.accent); Text("记录一个美好的计划"); Spacer(); Image(systemName: "checkmark.circle.fill").foregroundStyle(settings.accent) }; Text("颜色、背景和深浅模式会立即生效。").font(.caption).foregroundStyle(Palette.muted) }.frame(maxWidth: .infinity, alignment: .leading).appCard()
        }.padding(20).frame(maxWidth: .infinity) }.pageBackground().navigationTitle("主题设置").navigationBarTitleDisplayMode(.inline)
    }
}

struct LandscapeArtwork: View {
    let style: Int
    private var sky: [Color] { switch style { case 1: return [Color(hex: "91B6E5"), Color(hex: "F8C8B2"), Color(hex: "5A9BAC")]; case 2: return [Color(hex: "A2D2E0"), Color(hex: "B8DFDA"), Color(hex: "438692")]; case 3: return [Color(hex: "CFDFF0"), Color(hex: "F2E0B8"), Color(hex: "9EBB9D")]; default: return [Color(hex: "A5B5FF"), Color(hex: "D6BEF6"), Color(hex: "675EB0")] } }
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: sky), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let sunRect = CGRect(x: size.width * 0.62, y: size.height * 0.22, width: size.width * 0.18, height: size.width * 0.18)
            context.fill(Path(ellipseIn: sunRect), with: .color(Color.white.opacity(0.5)))
            for layer in 0..<4 {
                var path = Path(); let base = size.height * (0.45 + Double(layer) * 0.13)
                path.move(to: CGPoint(x: 0, y: base))
                for step in 0...12 { let x = size.width * Double(step) / 12; let y = base + sin(Double(step) * 0.64 + Double(layer) * 1.8) * (style == 1 ? 8 : 22); path.addLine(to: CGPoint(x: x, y: y)) }
                path.addLine(to: CGPoint(x: size.width, y: size.height)); path.addLine(to: CGPoint(x: 0, y: size.height)); path.closeSubpath()
                context.fill(path, with: .color(sky[2].opacity(0.25 + Double(layer) * 0.16)))
            }
            if style == 3 {
                for i in 0..<18 { let x = Double(i) * size.width / 18; let y = size.height * (0.75 + Double(i % 4) * 0.05); context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 4, height: 7)), with: .color(i % 2 == 0 ? .orange.opacity(0.75) : .white.opacity(0.8))) }
            }
        }.accessibilityHidden(true)
    }
}
