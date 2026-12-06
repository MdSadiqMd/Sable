import SwiftUI

/// Nickname, starting balance, and merging a duplicate account (a debit card, or one account written two ways).
struct AccountSheet: View {
    let account: AccountRow
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var nickname = ""
    @State private var balance = ""
    @State private var mergeTarget: AccountRow?
    @State private var disabled = false
    @State private var hidden = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(account.title).font(.headline)

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Nickname")
                    TextField("", text: $nickname, prompt: Text(account.bank).foregroundStyle(Theme.muted)).field()
                }

                if !account.isCard {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Current balance")
                        TextField(
                            "", text: $balance, prompt: Text(account.balance.map(Money.decimal) ?? "₹0.00").foregroundStyle(Theme.muted)
                        )
                        .keyboardType(.decimalPad)
                        .field()
                        Text("Enter it once from your bank app. Every SMS after this keeps it current.")
                            .font(.caption)
                            .foregroundStyle(Theme.label2)
                    }
                }

                ToggleRow(title: "Disabled", detail: "An account you no longer use. Its history stays.", isOn: $disabled)
                    .panel(fill: Theme.fill)
                ToggleRow(
                    title: "Not my account", detail: "Someone else's account texting this phone. Hidden everywhere; nothing is deleted.",
                    isOn: $hidden
                )
                .panel(fill: Theme.fill)

                PrimaryButton(title: "Save", disabled: !balance.isEmpty && Money.paise(balance) == nil, action: save)

                let others = store.accounts.filter { $0.id != account.id }
                if !others.isEmpty { mergeSection(others) }
            }
            .padding(20)
        }
        .sheetStyle([.medium, .large])
        .onAppear {
            nickname = account.nickname ?? ""
            disabled = account.disabled
        }
        .confirmationDialog(
            "Merge \(account.title) into \(mergeTarget?.title ?? "")?",
            isPresented: Binding(get: { mergeTarget != nil }, set: { if !$0 { mergeTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button("Merge") {
                if let target = mergeTarget { Database.shared.mergeAccount(account.id, into: target.id) }
                mergeTarget = nil
                store.reload()
                dismiss()
            }
        }
    }

    private func mergeSection(_ others: [AccountRow]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Same account as…")
            Menu {
                ForEach(others) { other in Button(other.title) { mergeTarget = other } }
            } label: {
                HStack {
                    Text("Merge into another account").font(.subheadline)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.label2)
                }
                .field()
            }
            Text(
                "For a debit card that shows up separately, or one account written two ways. Future SMS for it go to the account you pick."
            )
            .font(.caption)
            .foregroundStyle(Theme.label2)
        }
    }

    private func save() {
        let name = nickname.trimmingCharacters(in: .whitespaces)
        Database.shared.editAccount(account.id, nickname: name.isEmpty ? nil : name, balance: Money.paise(balance))
        Database.shared.setAccountDisabled(account.id, disabled)
        if hidden { Database.shared.setAccountHidden(account.id, true) }
        store.reload()
        dismiss()
    }
}
