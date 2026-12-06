import SwiftUI

/// One day's transactions with the day's spending.
struct TxnDay: Identifiable {
    let id: Date
    let title: String
    let spent: Int64
    let rows: [TxnRow]

    /// Rows arrive newest first, so days come out in order.
    static func group(_ rows: [TxnRow]) -> [TxnDay] {
        let cal = Calendar.current
        var days: [TxnDay] = []
        var current: [TxnRow] = []
        func flush() {
            guard let first = current.first else { return }
            let day = cal.startOfDay(for: first.at)
            let title = day.dayLabel
            let spent = current.filter { !$0.isCredit && $0.kind == .normal && !$0.debt && !$0.hidden && $0.salaryMonth == nil }.reduce(0) {
                $0 + $1.amount - $1.sharedOut
            }
            days.append(TxnDay(id: day, title: title, spent: spent, rows: current))
            current = []
        }
        for row in rows {
            if let last = current.last, !cal.isDate(last.at, inSameDayAs: row.at) { flush() }
            current.append(row)
        }
        flush()
        return days
    }
}

/// Day-grouped transaction list. A plain List, so long histories scroll smoothly (rows are recycled).
struct TxnList: View {
    let days: [TxnDay]
    @Binding var selected: TxnRow?

    var body: some View {
        List {
            ForEach(days) { day in
                Section {
                    ForEach(day.rows) { txn in
                        Button {
                            selected = txn
                        } label: {
                            TxnLine(txn: txn).cell()
                        }
                        .buttonStyle(.press)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                } header: {
                    HStack {
                        Text(day.title)
                        Spacer()
                        if day.spent > 0 { Text(Money.format(day.spent)).monospacedDigit().foregroundStyle(Theme.muted) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 6)
                    .frame(maxWidth: .infinity)
                    .background(Theme.background)
                    .listRowInsets(EdgeInsets())
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .overlay {
            if days.isEmpty {
                ContentUnavailableView("No transactions", systemImage: "indianrupeesign").foregroundStyle(Theme.muted)
            }
        }
    }
}
