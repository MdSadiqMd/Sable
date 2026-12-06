import SwiftUI

/// The chosen months' spending as one big interactive ring, the same categories ranked below it, then the
/// categories you didn't use, folded away.
struct CategoriesView: View {
    @Environment(Store.self) private var store
    @State private var spend: [Int64?: Int64] = [:]
    @State private var editing: CategoryRow?
    @State private var adding = false
    @State private var selected: Int64?
    @State private var scrubbing = false

    private var total: Int64 { spend.values.reduce(0, +) }
    private var ranked: [(category: CategoryRow?, amount: Int64)] {
        spend.map { (store.category($0.key), $0.value) }.sorted { $0.amount > $1.amount }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Categories") {
                HStack(spacing: 4) {
                    PeriodControl()
                    AddButton(label: "New category") { adding = true }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if ranked.isEmpty {
                        Text("Nothing spent in \(store.period.title).").font(.subheadline).foregroundStyle(Theme.muted)
                            .padding(.top, 8)
                    } else {
                        CategoryDonut(
                            slices: ranked.map { .init(category: $0.category, amount: $0.amount) }, total: total,
                            label: store.period.spentLabel, selected: $selected, scrubbing: $scrubbing
                        ) { store.open(.category($0?.id)) }
                        .padding(.top, 4)
                        VStack(spacing: 8) {
                            ForEach(ranked, id: \.category?.id) { item in
                                row(item.category, amount: item.amount)
                                    .opacity(selected == nil || selected == (item.category?.id ?? -1) ? 1 : 0.45)
                            }
                        }
                        .animation(Theme.quick, value: selected)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .scrollDisabled(scrubbing)
        }
        .task(id: "\(store.version)|\(store.period.start.timeIntervalSince1970)|\(store.period.months)") {
            // Top-level categories only, each including its subcategories; open one to see the breakdown.
            let fresh = store.rollUp(Database.shared.spendByCategory(from: store.period.start, to: store.period.end))
                .filter { $0.key == nil || store.category($0.key)?.parentId == nil }
            withAnimation(Theme.quick) {
                spend = fresh
                if let picked = selected, fresh[picked == -1 ? nil : picked] == nil { selected = nil }
            }
        }
        .sheet(item: $editing) { CategorySheet(category: $0) }
        .sheet(isPresented: $adding) { CategorySheet(category: nil) }
    }

    private func row(_ category: CategoryRow?, amount: Int64) -> some View {
        let budget = category?.budget
        let color = category.map { Color(category: $0.color) } ?? Theme.label2
        let over = budget.map { amount > $0 } ?? false
        return Button {
            store.open(.category(category?.id))
        } label: {
            SpendRow(
                title: category?.name ?? "Uncategorised", amount: amount,
                fraction: Double(amount) / Double(max(1, budget ?? total)),
                figure: budget.map { over ? "\(Money.format(amount - $0)) over" : "\(Money.format($0 - amount)) left" }
                    ?? SpendRow<Avatar>.percent(amount, of: total),
                color: color, alert: over
            ) {
                Avatar(name: "?", category: category, size: 32)
            }
        }
        .buttonStyle(.press)
        .contextMenu {
            if let category { Button("Edit", systemImage: "pencil") { editing = category } }
        }
    }
}
