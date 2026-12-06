import SwiftUI

struct Slice: Identifiable {
    let id: Int64
    let category: CategoryRow?
    var value: Int64
    /// The part of `value` that is pay moved on: shown on the Overview, never counted as spending.
    var moved: Int64 = 0

    var color: Color { category.map { Color(category: $0.color) } ?? Theme.label2 }
}

/// The month's top categories, one cell each. Each cell's tint fills to its share of spending (or of its
/// budget, when it has one), so the ranking reads at a glance without a separate chart.
struct CategoryBreakdown: View {
    let slices: [Slice]
    let total: Int64
    @Environment(Store.self) private var store

    private let shown = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: "Where it went",
                action: (slices.count > shown ? "All \(slices.count)" : "Categories", { store.go(.categories) }))
            VStack(spacing: 8) {
                ForEach(slices.prefix(shown)) { slice in
                    Button {
                        store.open(.category(slice.category?.id))
                    } label: {
                        row(slice)
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    private func row(_ slice: Slice) -> some View {
        let budget = slice.category?.budget
        let over = budget.map { slice.value > $0 } ?? false
        return SpendRow(
            title: slice.category?.name ?? "Uncategorised", amount: slice.value,
            fraction: Double(slice.value) / Double(max(1, budget ?? total)),
            figure: budget.map { over ? "\(Money.format(slice.value - $0)) over" : "\(Money.format($0 - slice.value)) left" }
                ?? SpendRow<Avatar>.percent(slice.value, of: total),
            color: slice.color, alert: over
        ) {
            Avatar(name: "?", category: slice.category, size: 32)
        }
    }
}
