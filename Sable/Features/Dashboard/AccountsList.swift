import SwiftUI

/// Each account with its last known balance. Tap for the account (balance, payments, bank details); long-press to edit.
struct AccountsList: View {
    @Environment(Store.self) private var store
    @State private var editing: AccountRow?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(store.accounts.count == 1 ? "Account" : "Accounts")
                Spacer()
                if let total = store.bankTotal {
                    Text(Money.format(total)).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(Theme.muted)
                }
            }
            VStack(spacing: 8) {
                ForEach(store.accounts) { account in
                    row(account)
                }
            }
        }
        .sheet(item: $editing) { AccountSheet(account: $0) }
    }

    private func row(_ account: AccountRow) -> some View {
        HStack(spacing: 12) {
            BankLogo(bank: account.bank)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(account.nickname ?? account.bank).font(.body.weight(.semibold)).lineLimit(1)
                    if account.disabled { Badge(text: "Disabled", color: Theme.label2) }
                }
                if account.untracked > 0 {
                    Text("\(Money.format(account.untracked)) missing")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Theme.warning)
                } else {
                    Text(account.masked)
                        .font(.subheadline)
                        .monospacedDigit()
                        .tracking(0.5)
                        .foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 8)
            if account.disabled {
                EmptyView()
            } else if let balance = account.balance {
                Text(Money.format(balance)).font(.body.weight(.semibold)).monospacedDigit()
            } else if account.isCard {
                Text("Credit card").font(.subheadline).foregroundStyle(Theme.muted)
            } else {
                Button("Add balance") { editing = account }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.muted)
            }
        }
        .cell()
        .opacity(account.disabled ? 0.6 : 1)
        .contentShape(.rect)
        .onTapGesture { store.open(.account(account.id)) }
        .contextMenu { Button("Edit account", systemImage: "pencil") { editing = account } }
    }
}
