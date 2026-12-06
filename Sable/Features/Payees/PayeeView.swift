import SwiftUI

/// Everything with one person or place: totals, your name and category for them, debts, and every payment.
struct PayeeView: View {
    let key: String
    @Environment(Store.self) private var store
    @State private var rows: [TxnRow] = []
    @State private var totals: (month: Int64, all: Int64, count: Int, received: Int64) = (0, 0, 0, 0)
    @State private var name = ""
    @State private var category: Int64?
    @State private var rules: [RuleRow] = []
    @State private var debt: Int64 = 0
    @State private var selected: TxnRow?
    @State private var settling = false
    @State private var planning = false

    private var title: String { Database.shared.payeeName(key) ?? "Unnamed" }
    private var payments: [TxnRow] { rows.filter { !$0.isCredit } }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: title.displayName, back: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    stats
                    if debt != 0 { debtCard }
                    if !key.isEmpty { mapSection }
                    history
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .task(id: store.version) { load() }
        .onDisappear(perform: saveName)
        .sheet(item: $selected) { TransactionSheet(txnId: $0.id) }
        .sheet(isPresented: $settling) {
            AddTransactionSheet(name: title, amount: abs(debt), isCredit: debt > 0, debt: true)
        }
        .sheet(isPresented: $planning) {
            PlanSheet(
                plan: nil, title: title, payeeKey: key, amount: payments.first?.amount ?? 0,
                day: rows.first.map { Calendar.current.component(.day, from: $0.at) } ?? 1, category: category)
        }
    }

    private var stats: some View {
        let average = payments.isEmpty ? 0 : totals.all / Int64(payments.count)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Avatar(name: title, key: key, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    AmountText(paise: totals.all, size: 34)
                    Text("\(payments.count) payment\(payments.count == 1 ? "" : "s") in total").font(.footnote).foregroundStyle(
                        Theme.label2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SummaryStrip(items: [
                .init(label: "This month", paise: totals.month),
                .init(label: "Average payment", paise: average),
            ])
            if totals.received > 0 {
                Text("Received \(Money.format(totals.received)) from them").font(.caption).foregroundStyle(Theme.success)
            }
        }
        .padding(.top, 4)
    }

    private var debtCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(debt > 0 ? "Owes you" : "You owe").font(.subheadline).foregroundStyle(Theme.muted)
                Text(Money.format(abs(debt)))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(debt > 0 ? Theme.success : Theme.error)
            }
            Spacer()
            GhostButton(title: "Settled in cash", systemImage: "banknote") { settling = true }
        }
        .padding(14)
        .panel()
    }

    private var mapSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Name")
            TextField("", text: $name, prompt: Text(title.displayName).foregroundStyle(Theme.muted))
                .field()
                .onSubmit(saveName)
            CategoryMenuRow(selection: category) { new in
                category = new
                Database.shared.setPayeeCategory(key, new)
                store.reload()
            }
            .padding(.top, 4)
            if !rules.isEmpty { rulesList }
        }
    }

    /// Amount rules for this payee ("₹299 → Mom's recharge"). Create one from a payment with "Apply to: Every ₹299".
    private var rulesList: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("By amount").padding(.top, 10)
            VStack(spacing: 8) {
                ForEach(rules) { rule in
                    HStack(spacing: 12) {
                        Text(Money.format(rule.amount))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .frame(minWidth: 64, alignment: .leading)
                        Image(systemName: "arrow.right").font(.subheadline).foregroundStyle(Theme.muted)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rule.title ?? title).font(.subheadline).lineLimit(1)
                            if rule.categoryId != nil {
                                Text(store.category(rule.categoryId)?.name ?? "Uncategorised").font(.subheadline).foregroundStyle(
                                    Theme.muted
                                ).lineLimit(1)
                            }
                        }
                        Spacer()
                        Button {
                            Database.shared.deleteRule(rule.id)
                            store.reload()
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.label2)
                                .frame(width: 24, height: 24).background(Theme.fill, in: .circle)
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Remove rule for \(Money.format(rule.amount))")
                    }
                    .cell()
                }
            }
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel("\(rows.count) payment\(rows.count == 1 ? "" : "s")")
                Spacer()
                if !key.isEmpty, !payments.isEmpty {
                    GhostButton(title: "Repeat monthly", systemImage: "calendar") { planning = true }
                }
            }
            VStack(spacing: 8) {
                ForEach(rows) { txn in
                    Button {
                        selected = txn
                    } label: {
                        visit(txn)
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    private func visit(_ txn: TxnRow) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(txn.at.dayLabel).font(.body.weight(.semibold))
                Text("\(txn.at.formatted(date: .omitted, time: .shortened)) · \(txn.account)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            if txn.debt { Badge(text: txn.debtKind == 1 ? "Lent" : "Borrowed", color: Theme.primary) }
            Text(txn.signedAmount)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(txn.isIncome ? Theme.success : Theme.foreground)
        }
        .cell()
    }

    private func load() {
        let db = Database.shared
        rows = db.txns(TxnFilter(payee: key, limit: 1000))
        let start = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now
        totals = db.payeeTotals(key: key, since: start)
        name = db.payeeMapName(key) ?? ""
        category = db.payeeCategory(key)
        rules = db.rules(payee: key)
        debt = db.debts().first { $0.key == key }?.net ?? 0
    }

    private func saveName() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, trimmed != (Database.shared.payeeMapName(key) ?? "") else { return }
        Database.shared.setPayeeName(key, trimmed.isEmpty ? nil : trimmed)
        store.reload()
    }
}
