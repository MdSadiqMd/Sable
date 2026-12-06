import SwiftUI

/// One month on its own: change what a source paid or the tax taken that month (the rest of the history stays
/// as it is), and add or remove extras like a bonus. Take-home at the top updates as you type.
struct IncomeMonthSheet: View {
    let month: Int
    let book: IncomeBook
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var values: [Int64: (gross: String, tax: String)]
    @State private var extraTitle = ""
    @State private var extraAmount = ""
    @State private var extraTax = ""

    init(month: Int, book: IncomeBook) {
        self.month = month
        self.book = book
        var start: [Int64: (String, String)] = [:]
        for source in book.sources {
            if let line = book.line(source.id, in: month) {
                start[source.id] = (IncomeSourceSheet.text(line.gross), IncomeSourceSheet.text(line.tax))
            }
        }
        _values = State(initialValue: start)
    }

    private var active: [IncomeSource] { book.sources.filter { book.rate($0.id, in: month) != nil } }
    private var extras: [IncomeExtra] { book.extras.filter { $0.month == month } }
    private var takeHome: Int64 {
        active.reduce(0) { sum, source in
            let v = values[source.id]
            return sum + (Money.paise(v?.gross ?? "") ?? 0) - (Money.paise(v?.tax ?? "") ?? 0)
        } + extras.reduce(0) { $0 + $1.gross - $1.tax } + (Money.paise(extraAmount) ?? 0) - (Money.paise(extraTax) ?? 0)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text((Date(monthKey: month) ?? .now).formatted(.dateTime.month(.wide).year())).font(.headline)
                    Text("Take-home \(Money.format(takeHome))").font(.subheadline).monospacedDigit().foregroundStyle(Theme.success)
                        .contentTransition(.numericText())
                }
                if active.isEmpty {
                    Text("No regular income in this month. Extras below still count.").font(.footnote).foregroundStyle(Theme.muted)
                }
                ForEach(active) { source in sourceCard(source) }
                extrasSection
                PrimaryButton(title: "Save", action: save)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheetStyle([.large])
    }

    private func sourceCard(_ source: IncomeSource) -> some View {
        let usual = book.rate(source.id, in: month)
        let changed = book.overrides.contains { $0.sourceId == source.id && $0.month == month }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(source.name).font(.subheadline.weight(.semibold))
                Spacer()
                if changed {
                    Button("Back to usual") {
                        if let usual { values[source.id] = (IncomeSourceSheet.text(usual.gross), IncomeSourceSheet.text(usual.tax)) }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.muted)
                }
            }
            HStack(spacing: 10) {
                field("Before tax", text: Binding(get: { values[source.id]?.gross ?? "" }, set: { values[source.id]?.gross = $0 }))
                field("Tax deducted", text: Binding(get: { values[source.id]?.tax ?? "" }, set: { values[source.id]?.tax = $0 }))
            }
            if let usual {
                Text("Usually \(Money.format(usual.gross)) before \(Money.format(usual.tax)) tax").font(.caption).foregroundStyle(
                    Theme.label2)
            }
        }
        .padding(14)
        .panel(fill: Theme.fill)
    }

    private var extrasSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Extras this month")
            ForEach(extras) { extra in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(extra.title).font(.subheadline.weight(.medium))
                        if extra.tax > 0 { Text("\(Money.format(extra.tax)) tax").font(.caption).foregroundStyle(Theme.label2) }
                    }
                    Spacer()
                    Text(Money.format(extra.gross - extra.tax)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    Button {
                        Database.shared.deleteIncomeExtra(extra.id)
                        store.reload()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(Theme.label2).frame(
                            width: 28, height: 28)
                    }
                    .accessibilityLabel("Remove \(extra.title)")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .panel(fill: Theme.fill)
            }
            VStack(spacing: 10) {
                TextField("", text: $extraTitle, prompt: Text("e.g. Bonus, Gift, Tax refund").foregroundStyle(Theme.muted)).field()
                HStack(spacing: 10) {
                    field("Amount", text: $extraAmount)
                    field("Tax deducted", text: $extraTax)
                }
            }
            Text("An extra counts in this month only.").font(.caption).foregroundStyle(Theme.label2)
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.label2)
            TextField("", text: text, prompt: Text("₹0").foregroundStyle(Theme.muted))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .keyboardType(.decimalPad)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(fill: Theme.background.opacity(0.4), stroke: Theme.input, radius: Theme.radius)
    }

    /// A month that matches the usual pay has no change stored, so later raises still flow into it.
    private func save() {
        let db = Database.shared
        db.transaction {
            for source in active {
                guard let usual = book.rate(source.id, in: month), let v = values[source.id] else { continue }
                let gross = Money.paise(v.gross) ?? usual.gross
                let tax = Money.paise(v.tax) ?? 0
                db.saveIncomeOverride(
                    IncomeOverride(
                        sourceId: source.id, month: month, gross: gross == usual.gross ? nil : gross, tax: tax == usual.tax ? nil : tax))
            }
            let title = extraTitle.trimmingCharacters(in: .whitespaces)
            if let amount = Money.paise(extraAmount), amount > 0 {
                db.addIncomeExtra(month: month, title: title.isEmpty ? "Extra" : title, gross: amount, tax: Money.paise(extraTax) ?? 0)
            }
        }
        store.reload()
        store.show("Saved")
        dismiss()
    }
}
