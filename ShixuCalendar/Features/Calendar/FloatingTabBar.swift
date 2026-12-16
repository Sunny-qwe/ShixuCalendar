import SwiftUI

struct FloatingTabBar: View {
    @Binding var selection: MainTab
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ScaledMetric(relativeTo: .caption) private var itemHeight: CGFloat = 54
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 21

    private struct TabItem: Identifiable {
        let id: MainTab
        let title: String
        let symbol: String
        let selectedSymbol: String
    }

    private static let items = [
        TabItem(id: .calendar, title: "日历", symbol: "calendar", selectedSymbol: "calendar"),
        TabItem(id: .tasks, title: "待办", symbol: "checkmark.circle", selectedSymbol: "checkmark.circle.fill"),
        TabItem(id: .views, title: "视图", symbol: "square.grid.2x2", selectedSymbol: "square.grid.2x2.fill"),
        TabItem(id: .profile, title: "我的", symbol: "person", selectedSymbol: "person.fill")
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.items) { item in
                tabButton(item)
            }
        }
        .padding(7)
        .background {
            if reduceTransparency {
                Capsule().fill(Color(uiColor: .secondarySystemBackground))
            } else {
                Capsule().fill(.regularMaterial)
            }
        }
        .overlay { Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.10), radius: 16, x: 0, y: 5)
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("主导航")
    }

    private func tabButton(_ item: TabItem) -> some View {
        let selected = selection == item.id
        return Button { selection = item.id } label: {
            VStack(spacing: 4) {
                Image(systemName: selected ? item.selectedSymbol : item.symbol)
                    .font(.system(size: iconSize, weight: selected ? .semibold : .regular))
                Text(item.title).font(.caption2.weight(selected ? .semibold : .medium))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? settings.accent : Palette.muted)
            .frame(maxWidth: .infinity)
            .frame(minHeight: max(44, itemHeight))
            .background(selected ? settings.accent.opacity(0.12) : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tab.\(item.id)")
    }
}
