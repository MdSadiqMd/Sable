import SwiftUI

/// Splits and debts in one place. Splits come from bills you share (or someone shares with you); debts from
/// payments marked "Track as debt". Both settle themselves when the matching UPI payment SMS arrives.
struct DebtsView: View {
    @Environment(Store.self) private var store
    @State private var debts: [DebtRow] = []
    @State private var splits: [SplitRow] = []
    @State private var adding: AddKind?
    @State private var dueFor: DebtRow?

    enum AddKind: Identifiable {
        case iPaid, theyPaid
        var id: Self { self }
    }

    private var lent: [DebtRow] { debts.filter { $0.lent && $0.net != 0 } }
    private var borrowed: [DebtRow] { debts.filter { !$0.lent && $0.net != 0 } }
    private var owed: Int64 { lent.reduce(0) { $0 + $1.open } + splits.reduce(0) { $0 + $1.owedToYou } }
    private var owe: Int64 { borrowed.reduce(0) { $0 + $1.open } + splits.reduce(0) { $0 + $1.youOwe } }
    private var openSplits: [SplitRow] { splits.filter { !$0.open.isEmpty } }
    private var settledSplits: [SplitRow] { splits.filter { $0.open.isEmpty } }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Splits & debts") {
                Menu {
                    Button("Split a bill I paid", systemImage: "person.2") { adding = .iPaid }
                    Button("Someone paid for me", systemImage: "arrow.uturn.left") { adding = .theyPaid }
                } label: {
                    Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).frame(width: 32, height: 32)
                }
                .accessibilityLabel("New split")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if debts.isEmpty && splits.isEmpty {
                        EmptyState(
                            symbol: "person.2",
                            title: "Split once, settle automatically",
                            message:
                                "Open a bill you paid and tap Split bill. Each person gets a UPI link and QR for their share, and their payment SMS marks it paid. Only your share counts as spending.",
                            action: ("Find a bill", { store.go(.activity) }))
                    } else if owed == 0 && owe == 0 {
                        settled
                    } else {
                        balance
                    }
                    list("Lent · coming back to you", lent)
                    list("Borrowed · you return", borrowed)
                    splitList("Open splits", openSplits)
                    splitList("Settled splits", Array(settledSplits.prefix(10)))
                    list("Settled", debts.filter { $0.net == 0 })
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .task(id: store.version) {
            let db = Database.shared
            let (freshDebts, freshSplits) = (db.debts(), db.splits())
            withAnimation(Theme.quick) {
                debts = freshDebts
                splits = freshSplits
            }
        }
        .sheet(item: $adding) { kind in SplitSheet(bill: nil, theyPaid: kind == .theyPaid) }
        .sheet(item: $dueFor) { debt in DebtDueSheet(debt: debt) }
    }

    /// Both directions side by side; only a non-zero amount takes its colour.
    private var balance: some View {
        HStack(spacing: 0) {
            side("Owed to you", owed, tint: Theme.success)
            Rectangle().fill(Theme.border).frame(width: 1).padding(.vertical, 4)
            side("You owe", owe, tint: Theme.error).padding(.leading, 16)
        }
        .padding(.top, 8)
    }

    /// Nothing open either way: one calm line instead of two ₹0s.
    private var settled: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.success)
                .frame(width: 40, height: 40)
                .background(Theme.success.opacity(0.14), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text("All settled").font(.body.weight(.semibold))
                Text("Nobody owes you, and you owe nobody.").font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }
        .cell()
        .padding(.top, 4)
    }

    private func side(_ label: String, _ paise: Int64, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.footnote).foregroundStyle(Theme.label2)
            AmountText(paise: paise, size: 32, color: paise > 0 ? tint : Theme.foreground)
            Text(paise > 0 ? "Open" : "All settled").font(.subheadline).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func splitList(_ title: String, _ rows: [SplitRow]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(title)
                VStack(spacing: 8) {
                    ForEach(rows) { split in
                        Button {
                            store.open(.split(split.id))
                        } label: {
                            splitRow(split)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
        }
    }

    private func splitRow(_ split: SplitRow) -> some View {
        let paid = split.shares.count - split.open.count
        let theyPaid = split.shares.first?.theyOwe == false
        return HStack(spacing: 12) {
            IconTile(symbol: theyPaid ? "arrow.uturn.left" : "person.2", color: Theme.foreground)
            VStack(alignment: .leading, spacing: 3) {
                Text(split.title.displayName).font(.body.weight(.semibold)).lineLimit(1)
                Text(split.shares.map(\.name).joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.format(split.open.isEmpty ? split.total : theyPaid ? split.youOwe : split.owedToYou)).font(
                    .subheadline.weight(.medium)
                ).monospacedDigit()
                    .foregroundStyle(split.open.isEmpty ? Theme.label2 : theyPaid ? Theme.error : Theme.success)
                Text(split.open.isEmpty ? "Settled" : "\(paid) of \(split.shares.count) paid").font(.subheadline).foregroundStyle(
                    Theme.muted)
            }
        }
        .cell()
        .contentShape(.rect)
    }

    @ViewBuilder
    private func list(_ title: String, _ rows: [DebtRow]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(title)
                VStack(spacing: 8) {
                    ForEach(rows) { debt in
                        Button {
                            store.open(.payee(debt.key))
                        } label: {
                            row(debt)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
        }
    }

    /// The deadline is the one tappable detail on the row: set it, see it, and see it turn red when it's passed.
    private func row(_ debt: DebtRow) -> some View {
        HStack(spacing: 12) {
            Avatar(name: debt.name, key: debt.key)
            VStack(alignment: .leading, spacing: 3) {
                Text(debt.name.displayName).font(.body.weight(.semibold)).lineLimit(1)
                if debt.net == 0 {
                    Text("Settled").font(.subheadline).foregroundStyle(Theme.muted)
                } else {
                    Button {
                        dueFor = debt
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "calendar").font(.caption2.weight(.semibold))
                            Text(dueLabel(debt)).font(.subheadline)
                        }
                        .foregroundStyle(debt.overdue ? Theme.error : debt.due == nil ? Theme.label2 : Theme.muted)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
            Text(Money.format(debt.open))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(debt.net == 0 ? Theme.label2 : debt.lent ? Theme.success : Theme.error)
        }
        .cell()
    }

    private func dueLabel(_ debt: DebtRow) -> String {
        guard let due = debt.due else { return "Set a deadline" }
        return (debt.overdue ? "Overdue since " : "Due ") + due.shortDay
    }
}

/// Pick when the money is due back (or due to be returned); clear it to drop the deadline.
struct DebtDueSheet: View {
    let debt: DebtRow
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var due = Date.now

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(debt.name.displayName).font(.headline)
                Text(debt.lent ? "\(Money.format(debt.open)) to come back by" : "\(Money.format(debt.open)) to return by")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            DatePicker("", selection: $due, displayedComponents: .date).datePickerStyle(.graphical).tint(Theme.primary)
            PrimaryButton(title: "Save deadline") {
                Database.shared.setDebtDue(debt.key, Calendar.current.startOfDay(for: due))
                Reminders.sync()
                store.reload()
                dismiss()
            }
            if debt.due != nil {
                Button("Remove deadline") {
                    Database.shared.setDebtDue(debt.key, nil)
                    Reminders.sync()
                    store.reload()
                    dismiss()
                }
                .font(.subheadline).foregroundStyle(Theme.error).frame(maxWidth: .infinity)
            }
        }
        .padding(20)
        .sheetStyle([.large])
        .onAppear { due = debt.due ?? .now }
    }
}
