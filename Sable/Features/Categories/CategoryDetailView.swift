import SwiftUI

/// One category: its total and budget, its subcategories (Bills › Mobile recharge › Mom's phone), and who you
/// paid inside it (each hotel under Food). Totals include everything nested underneath.
struct CategoryDetailView: View {
    let categoryId: Int64?
    @Environment(Store.self) private var store
    @State private var payees: [PayeeTotal] = []
    @State private var editing = false
    @State private var addingSub = false
    @State private var subtotals: [Int64?: Int64] = [:]

    private var category: CategoryRow? { store.category(categoryId) }
    private var total: Int64 { payees.reduce(0) { $0 + $1.total } }
    private var tint: Color { Color(category: category?.color ?? 0xA3A3A3) }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: category?.name ?? "Uncategorised", back: true) {
                HStack(spacing: 4) {
                    PeriodControl()
                    if category != nil {
                        Button {
                            editing = true
                        } label: {
                            Image(systemName: "pencil").font(.system(size: 14, weight: .semibold)).frame(width: 32, height: 32)
                        }
                        .accessibilityLabel("Edit category")
                    }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    summary
                    if categoryId != nil { subcategories }
                    places
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .task(id: "\(store.period.start.timeIntervalSince1970)|\(store.period.months)|\(store.version)") {
            let db = Database.shared
            let fresh = db.payees(inCategory: categoryId, period: store.period)
            let sums = store.rollUp(db.spendByCategory(from: store.period.start, to: store.period.end) + db.movedByCategory(store.period))
            withAnimation(Theme.quick) {
                payees = fresh
                subtotals = sums
            }
        }
        .sheet(isPresented: $editing) { if let category { CategorySheet(category: category) } }
        .sheet(isPresented: $addingSub) { CategorySheet(category: nil, parent: categoryId) }
    }

    /// Same hierarchy as the Overview: a small label, the big number, one line of context; the budget only when
    /// looking at this month. The category's name is already the page title, so no icon box repeats it.
    private var summary: some View {
        let count = payees.reduce(0) { $0 + $1.count }
        let parentTotal = category?.parentId.flatMap { subtotals[$0] }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let icon = category?.icon {
                    Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                }
                Text(store.period.spentLabel).foregroundStyle(Theme.label2)
                if let parent = category?.parentId {
                    Text("· in \(store.path(of: parent))").foregroundStyle(Theme.label2).lineLimit(1)
                }
            }
            .font(.footnote)
            AmountText(paise: total, size: 44)
            Text(
                [
                    count > 0 ? "\(count) payment\(count == 1 ? "" : "s")" : "Nothing spent",
                    parentTotal.flatMap {
                        $0 > 0 && total > 0
                            ? "\(SpendRow<Avatar>.percent(total, of: $0)) of \(store.category(category?.parentId)?.name ?? "")" : nil
                    },
                ].compactMap { $0 }.joined(separator: " · ")
            )
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            if let budget = category?.budget, store.period.isThisMonth {
                ProgressBar(fraction: Double(total) / Double(max(1, budget)), color: total > budget ? Theme.error : tint)
                    .padding(.top, 6)
                Text(
                    total > budget
                        ? "\(Money.format(total - budget)) over the \(Money.format(budget)) budget"
                        : "\(Money.format(budget - total)) left of \(Money.format(budget))"
                )
                .font(.caption)
                .foregroundStyle(total > budget ? Theme.error : Theme.label2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var places: some View {
        if payees.isEmpty {
            Text(
                "Nothing here yet. Set a payment's category from its details, and every later payment to that payee lands here automatically."
            )
            .font(.footnote)
            .foregroundStyle(Theme.label2)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("\(payees.count) place\(payees.count == 1 ? "" : "s")")
                VStack(spacing: 8) {
                    ForEach(payees) { payee in
                        Button {
                            store.open(.payee(payee.key))
                        } label: {
                            row(payee)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
        }
    }

    private func row(_ payee: PayeeTotal) -> some View {
        SpendRow(
            title: payee.name.displayName,
            subtitle:
                "\(payee.count) payment\(payee.count == 1 ? "" : "s") · last \(payee.last.formatted(.dateTime.day().month(.abbreviated)))",
            amount: payee.total, fraction: Double(payee.total) / Double(max(1, total)),
            figure: SpendRow<Avatar>.percent(payee.total, of: total), color: tint
        ) {
            Avatar(name: payee.name, key: payee.key, size: 32)
        }
    }

    /// Direct subcategories with totals that include their own nested ones. Tap to go a level deeper.
    private var subcategories: some View {
        let children = store.children(of: categoryId)
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(
                title: children.isEmpty ? "Subcategories" : "\(children.count) subcategor\(children.count == 1 ? "y" : "ies")",
                action: ("Add", { addingSub = true }))
            if children.isEmpty {
                Text(
                    "Split this into parts, like Mobile recharge › Mine and Mom's. Payments land in a subcategory through its category or an amount rule."
                )
                .font(.footnote)
                .foregroundStyle(Theme.label2)
            } else {
                VStack(spacing: 8) {
                    ForEach(children.sorted { (subtotals[$0.id] ?? 0) > (subtotals[$1.id] ?? 0) }) { child in
                        Button {
                            store.open(.category(child.id))
                        } label: {
                            let inside = store.children(of: child.id).map(\.name)
                            let spent = subtotals[child.id] ?? 0
                            SpendRow(
                                title: child.name, subtitle: inside.isEmpty ? nil : inside.formatted(.list(type: .and)), amount: spent,
                                fraction: Double(spent) / Double(max(1, total)), figure: SpendRow<Avatar>.percent(spent, of: total),
                                color: Color(category: child.color), chevron: true
                            ) {
                                Avatar(name: "?", category: child, size: 32)
                            }
                        }
                        .buttonStyle(.press)
                    }
                }
            }
        }
    }
}
