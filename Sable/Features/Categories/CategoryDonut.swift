import Charts
import SwiftUI

/// The period's spending as one large ring. Tap a slice to bring it forward (tap it again to let go), or touch
/// and hold and slide around the ring to sweep through categories. The centre shows the total, or the
/// selected category; tapping the centre then opens it.
struct CategoryDonut: View {
    struct Slice: Identifiable {
        let category: CategoryRow?
        let amount: Int64
        var id: Int64 { category?.id ?? -1 }
        var color: Color { category.map { Color(category: $0.color) } ?? Theme.label2 }
    }

    let slices: [Slice]
    let total: Int64
    let label: String
    @Binding var selected: Int64?
    @Binding var scrubbing: Bool
    let open: (CategoryRow?) -> Void
    @State private var shown = false

    private static let inner = 0.66

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                ring
                center.frame(width: side * Self.inner * 0.9)
            }
            .frame(width: side, height: side)
            .contentShape(.circle)
            .onTapGesture { location in tap(at: location, side: side) }
            .gesture(HoldToScrub { location in scrub(to: location, side: side) })
            .frame(maxWidth: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 320)
        .frame(maxWidth: .infinity)
        // Opens with a short spin and settle, so the ring feels like an object rather than a picture.
        .scaleEffect(shown ? 1 : 0.86)
        .rotationEffect(.degrees(shown ? 0 : -30))
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(.spring(duration: 0.7, bounce: 0.22)) { shown = true } }
        .animation(.spring(duration: 0.32, bounce: 0.3), value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spending by category")
        .accessibilityValue(slices.map { "\($0.category?.name ?? "Uncategorised") \(Money.format($0.amount))" }.joined(separator: ", "))
    }

    private var ring: some View {
        Chart(slices) { slice in
            let on = selected == slice.id
            SectorMark(
                angle: .value("Spent", slice.amount),
                innerRadius: .ratio(on ? Self.inner - 0.03 : Self.inner),
                outerRadius: .ratio(on ? 1 : 0.92),
                angularInset: 1.5
            )
            .cornerRadius(5)
            .foregroundStyle(slice.color)
            .opacity(selected == nil || on ? 1 : 0.28)
        }
        .chartLegend(.hidden)
    }

    @ViewBuilder
    private var center: some View {
        if let slice = slices.first(where: { $0.id == selected }) {
            Button {
                open(slice.category)
            } label: {
                VStack(spacing: 6) {
                    Avatar(name: "?", category: slice.category, size: 38)
                    Text(slice.category?.name ?? "Uncategorised").font(.subheadline.weight(.semibold)).lineLimit(1)
                    AmountText(paise: slice.amount, size: 26)
                    HStack(spacing: 3) {
                        Text(SpendRow<Avatar>.percent(slice.amount, of: total))
                        Text("·")
                        Text("Open")
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                }
            }
            .buttonStyle(.press)
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
            .id(slice.id)
        } else {
            VStack(spacing: 4) {
                Text(label).font(.footnote).foregroundStyle(Theme.label2).lineLimit(1)
                AmountText(paise: total, size: 32)
                Text("\(slices.count) categor\(slices.count == 1 ? "y" : "ies")").font(.footnote).foregroundStyle(Theme.muted)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
        }
    }

    /// Which slice sits under a point: angle measured clockwise from 12 o'clock (where the first slice starts),
    /// matched against each slice's running share of the total.
    private func slice(at location: CGPoint, side: CGFloat) -> Slice? {
        let dx = location.x - side / 2, dy = location.y - side / 2
        let radius = hypot(dx, dy) / (side / 2)
        guard radius > Self.inner * 0.85, radius < 1.08, total > 0 else { return nil }
        var angle = atan2(dx, -dy)
        if angle < 0 { angle += 2 * .pi }
        let target = Double(angle / (2 * .pi)) * Double(total)
        var running = 0.0
        for slice in slices {
            running += Double(slice.amount)
            if target <= running { return slice }
        }
        return slices.last
    }

    private func tap(at location: CGPoint, side: CGFloat) {
        let radius = hypot(location.x - side / 2, location.y - side / 2) / (side / 2)
        if radius < Self.inner * 0.85 {
            // The centre: open the selected category; the button handles that, so only clear when nothing's picked.
            return
        }
        let hit = slice(at: location, side: side)?.id
        selected = hit == selected ? nil : hit
    }

    private func scrub(to location: CGPoint?, side: CGFloat) {
        guard let location else {
            scrubbing = false
            return
        }
        scrubbing = true
        if let id = slice(at: location, side: side)?.id, id != selected { selected = id }
    }
}
