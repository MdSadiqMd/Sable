import SwiftUI

/// One account: its balance, its payments, which income lands in it, and the bank details you keep for it.
/// The details are sealed on this phone (see Vault) and only opened on screen after Face ID or the passcode.
struct AccountDetailView: View {
    let id: Int64
    @Environment(Store.self) private var store
    @State private var details: BankDetails?
    @State private var draft = BankDetails()
    @State private var editingDetails = false
    @State private var editingAccount = false
    @State private var incomes: [IncomeSource] = []

    private var account: AccountRow? { store.accounts.first { $0.id == id } }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: account.map { $0.nickname ?? $0.bank } ?? "Account", back: true) {
                Button {
                    editingAccount = true
                } label: {
                    Image(systemName: "pencil").font(.system(size: 14, weight: .semibold)).frame(width: 32, height: 32)
                }
                .accessibilityLabel("Edit account")
            }
            if let account {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        hero(account)
                        if !incomes.isEmpty { incomeRow }
                        detailsSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .sheet(isPresented: $editingAccount) { AccountSheet(account: account) }
            }
        }
        .task(id: "\(store.version)|\(store.privateUnlocked)") {
            let db = Database.shared
            incomes = db.incomeBook().sources.filter { $0.accountId == id }
            details = store.privateUnlocked ? db.bankDetails(id) : nil
        }
        .onDisappear { store.lockPrivate() }
    }

    private func hero(_ account: AccountRow) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                BankLogo(bank: account.bank, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(account.kindLabel).font(.subheadline.weight(.semibold))
                        if account.disabled { Badge(text: "Disabled", color: Theme.label2) }
                    }
                    Text(account.masked).font(.footnote).monospacedDigit().tracking(0.5).foregroundStyle(Theme.muted)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(account.isCard ? "Credit card" : "Balance").font(.footnote).foregroundStyle(Theme.label2)
                if let balance = account.balance, !account.disabled {
                    AmountText(paise: balance, size: 40)
                    if let at = account.balanceAt {
                        Text("Bank's last SMS balance was \(at.formatted(.relative(presentation: .named))), plus the payments after it")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                } else if !account.isCard {
                    Button("Add balance") { editingAccount = true }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.primary)
                }
            }
            if account.untracked > 0 { missing(account) }
            GhostButton(title: "Payments", systemImage: "list.bullet") { store.go(.activity, account: account) }
        }
    }

    /// The bank's balances moved more than the payments here explain: the bank didn't text the rest.
    private func missing(_ account: AccountRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Money.format(account.untracked)) spent this month isn't here")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.warning)
            Text(
                "\(account.bank)'s SMS balances dropped by that much more than the payments Sable has. The bank didn't text those payments. Save a PhonePe statement (History › My Statements › CSV) or a Google Pay statement PDF to Files › Sable to fill them in."
            )
            .font(.footnote)
            .foregroundStyle(Theme.muted)
        }
        .cell()
    }

    private var incomeRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "briefcase")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.success)
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(0.07), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(incomes.contains(where: \.isSalary) ? "Your salary lands here" : "Income lands here").font(
                    .subheadline.weight(.semibold))
                Text(incomes.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer()
        }
        .cell()
    }

    @ViewBuilder
    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Bank details")
                Spacer()
                if store.privateUnlocked && !editingDetails {
                    Button(details == nil ? "Add" : "Edit") {
                        draft = details ?? BankDetails()
                        withAnimation(Theme.quick) { editingDetails = true }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.muted)
                }
            }
            if !store.privateUnlocked {
                Button {
                    Task { await store.unlockPrivate() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "lock").font(.system(size: 14, weight: .semibold)).frame(width: 36, height: 36)
                            .background(Color.white.opacity(0.07), in: .circle)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hidden").font(.subheadline.weight(.semibold))
                            Text("Account number, IFSC and more").font(.caption).foregroundStyle(
                                Theme.muted)
                        }
                        Spacer()
                    }
                    .cell()
                }
                .buttonStyle(.press)
            } else if editingDetails {
                form
            } else if let details {
                filled(details)
            } else {
                Text("No bank details yet.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            Text(
                "Encrypted on this iPhone. Can't be opened on another phone."
            )
            .font(.caption)
            .foregroundStyle(Theme.label2)
        }
    }

    private var fields: [(String, WritableKeyPath<BankDetails, String>, Bool)] {
        [
            ("Account holder", \.holder, false), ("Account number", \.number, true), ("IFSC", \.ifsc, true),
            ("Branch", \.branch, false), ("Customer ID", \.customerId, true), ("UPI ID", \.upi, true), ("Note", \.note, false),
        ]
    }

    /// Each value on its own line; tap one to copy it.
    private func filled(_ details: BankDetails) -> some View {
        VStack(spacing: 0) {
            ForEach(fields.filter { !details[keyPath: $0.1].isEmpty }, id: \.0) { title, path, mono in
                Button {
                    UIPasteboard.general.string = details[keyPath: path]
                    store.show("\(title) copied")
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(title).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                        Spacer(minLength: 8)
                        Text(details[keyPath: path])
                            .font(mono ? .subheadline.monospaced() : .subheadline)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                        Image(systemName: "doc.on.doc").font(.caption2).foregroundStyle(Theme.label2)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(.rect)
                }
                .buttonStyle(.press)
            }
        }
        .panel()
    }

    private var form: some View {
        VStack(spacing: 10) {
            ForEach(fields, id: \.0) { title, path, mono in
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.caption).foregroundStyle(Theme.label2)
                    TextField("", text: Binding(get: { draft[keyPath: path] }, set: { draft[keyPath: path] = $0 }))
                        .font(mono ? .subheadline.monospaced() : .subheadline)
                        .textInputAutocapitalization(mono ? .characters : .words)
                        .autocorrectionDisabled()
                        .field()
                }
            }
            HStack(spacing: 10) {
                GhostButton(title: "Cancel") { withAnimation(Theme.quick) { editingDetails = false } }
                PrimaryButton(title: "Save") {
                    if Database.shared.saveBankDetails(draft, for: id) {
                        details = draft.isEmpty ? nil : draft
                        withAnimation(Theme.quick) { editingDetails = false }
                        store.show("Saved, encrypted")
                    } else {
                        store.show("Couldn't encrypt on this phone; nothing was saved")
                    }
                }
            }
        }
    }
}
