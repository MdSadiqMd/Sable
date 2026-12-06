import SwiftUI

/// iOS 26's floating tab bar, in Liquid Glass: Overview, Activity, Categories and More, with the add button
/// set apart the way iOS sets apart its search tab. More holds every other screen and shows a dot while
/// something waits in Review.
struct TabBar: View {
    let onMore: () -> Void
    let onAdd: () -> Void
    @Environment(Store.self) private var store
    @Namespace private var mark

    private var current: BarTab { BarTab.of(store.screen) }

    var body: some View {
        bar
            .animation(.snappy(duration: 0.28), value: current)
            .sensoryFeedback(.selection, trigger: current)
    }

    private func select(_ tab: BarTab) {
        if let screen = tab.screen { store.go(screen) } else { onMore() }
    }

    /// A dot on More while something waits in Review.
    private func badge(_ tab: BarTab) -> Bool { tab == .more && store.reviewCount > 0 }

    private var bar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(BarTab.allCases) { tab in
                    let on = tab == current
                    Button {
                        select(tab)
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon(selected: on)).font(.system(size: 17, weight: .medium)).frame(height: 22)
                            Text(tab.title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                        }
                        .foregroundStyle(on ? Theme.foreground : Theme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if on { Capsule().fill(Color.white.opacity(0.12)).matchedGeometryEffect(id: "mark", in: mark) }
                        }
                        .overlay(alignment: .topTrailing) { if badge(tab) { dot.offset(x: -14, y: 8) } }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(4)
            .frame(height: 62)
            .glassEffect(.regular, in: .capsule)
            Button(action: onAdd) {
                Image(systemName: "plus").font(.system(size: 19, weight: .semibold)).frame(width: 62, height: 62)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Add")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private var dot: some View {
        Circle().fill(Theme.error).frame(width: 7, height: 7).overlay(Circle().strokeBorder(Theme.background, lineWidth: 1.5))
    }
}
