import SwiftUI

/// Cash, or anything an SMS missed. Defaults to the Cash account.
struct AddTransactionSheet: View {
    var name = ""
    var amount: Int64?
    var isCredit = false
    var debt = false
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var nameText = ""
    @State private var credit = false
    @State private var isDebt = false
    @State private var date = Date.now
    @State private var category: Int64?
    @State private var account: Int64?
    @State private var note = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(debt ? "Settle up" : "Add payment").font(.headline)

                Segmented([(false, "Money out"), (true, "Money in")], selection: $credit)

                TextField("", text: $amountText, prompt: Text("₹0").foregroundStyle(Theme.muted))
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                    .keyboardType(.decimalPad)
                TextField("", text: $nameText, prompt: Text(credit ? "From" : "To").foregroundStyle(Theme.muted)).field()

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Category")
                    CategoryPicker(selection: $category)
                }

                VStack(spacing: 0) {
                    DatePicker("When", selection: $date, in: ...Date.now)
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    Divider().overlay(Theme.border)
                    HStack {
                        Text("Account").font(.subheadline)
                        Spacer()
                        Picker("Account", selection: $account) {
                            Text("Cash").tag(Int64?.none)
                            ForEach(store.accounts.filter { $0.bank != "Cash" }) { Text($0.title).tag(Optional($0.id)) }
                        }
                        .tint(Theme.muted)
                        .fixedSize()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    Divider().overlay(Theme.border)
                    ToggleRow(title: "Track as debt", isOn: $isDebt)
                }
                .panel(fill: Theme.fill)

                TextField("", text: $note, prompt: Text("Note").foregroundStyle(Theme.muted)).field()

                PrimaryButton(title: "Save", disabled: (Money.paise(amountText) ?? 0) <= 0, action: save)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheetStyle()
        .onAppear {
            nameText = name
            amountText = amount.map(Money.decimal) ?? ""
            credit = isCredit
            isDebt = debt
        }
    }

    private func save() {
        guard let paise = Money.paise(amountText), paise > 0 else { return }
        let db = Database.shared
        let trimmed = nameText.trimmingCharacters(in: .whitespaces)
        let n = note.trimmingCharacters(in: .whitespaces)
        let p = ParsedTxn(
            amount: paise, isCredit: credit, bank: nil, last4: nil, isCard: false, channel: account == nil ? "Cash" : "Manual",
            ref: nil, name: trimmed.isEmpty ? nil : trimmed, vpa: nil, date: date, balance: nil)
        _ = db.insertTxn(account: account ?? db.cashAccount(), raw: nil, p, categoryId: category, debt: isDebt, note: n.isEmpty ? nil : n)
        store.reload()
        store.show("Added \(Money.format(paise))")
        dismiss()
    }
}
