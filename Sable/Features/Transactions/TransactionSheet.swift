import SwiftUI

/// One payment. Every change applies immediately. "Apply to" decides how far a name and category reach:
/// this payment only, every payment of this exact amount to this payee (AIRTEL ₹299 = Mom's recharge),
/// or everything to this payee. Rules apply to past and future payments.
struct TransactionSheet: View {
    let txnId: Int64
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var txn: TxnRow?
    @State private var scope = Scope.payment
    @State private var name = ""
    @State private var note = ""
    @State private var category: Int64?
    @State private var debt = 0
    @State private var hidden = false
    @State private var split: SplitRow?
    @State private var planning = false
    @State private var splitting = false

    enum Scope: Hashable { case payment, amount, payee }

    var body: some View {
        Group {
            if let txn { content(txn) } else { Color.clear }
        }
        .sheetStyle([.medium, .large])
        .onAppear(perform: load)
        .onDisappear(perform: saveText)
        .sheet(isPresented: $planning) {
            if let txn {
                PlanSheet(
                    plan: nil, title: txn.name, payeeKey: txn.payeeKey, amount: txn.amount,
                    day: Calendar.current.component(.day, from: txn.at), category: txn.categoryId)
            }
        }
        .sheet(isPresented: $splitting, onDismiss: refresh) {
            if let txn { SplitSheet(bill: txn) }
        }
    }

    private func content(_ txn: TxnRow) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero(txn)
                review(txn)
                splitCard
                labels(txn)
                noteField
                toggles(txn)
                details(txn)
                actions(txn)
                if let raw = txn.raw { originalSMS(raw) }
                DestructiveButton(title: "Delete payment") {
                    Database.shared.deleteTxn(txn.id)
                    store.reload()
                    dismiss()
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Sections

    /// "Sent to", "Received from", "Refund from", or what a transfer or reversal is.
    private static func direction(_ txn: TxnRow) -> String {
        switch txn.kind {
        case .transfer: "Moved between your accounts"
        case .reversed: "Reversed"
        case .refund: "Refund from"
        case .normal: txn.isCredit ? "Received from" : "Sent to"
        }
    }

    private func hero(_ txn: TxnRow) -> some View {
        VStack(spacing: 8) {
            Avatar(name: txn.name, category: store.category(txn.categoryId), size: 52)
            Text(Self.direction(txn)).font(.caption).foregroundStyle(Theme.label2)
            Text(txn.name.displayName).font(.headline).multilineTextAlignment(.center)
            if txn.isPay {
                PayAmount {
                    AmountText(paise: txn.amount, size: 36, sign: "+", color: Theme.success)
                }
                if !store.privateUnlocked {
                    Button("Enter passcode to show") { Task { await store.unlockPrivate() } }.font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.primary)
                }
            } else {
                AmountText(
                    paise: txn.amount, size: 36, sign: txn.isCredit ? "+" : nil, color: txn.isIncome ? Theme.success : Theme.foreground)
            }
            Text("\(txn.at.dayLabel) at \(txn.at.formatted(date: .omitted, time: .shortened))").font(.footnote).foregroundStyle(
                Theme.label2)
            if txn.categoryId != nil {
                Text(store.path(of: txn.categoryId)).font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    /// Duplicate questions, shown only when there's something to decide.
    @ViewBuilder
    private func review(_ txn: TxnRow) -> some View {
        if txn.dupOf != nil {
            DecisionCard(
                text: "This might be the same payment as another SMS a few minutes apart.",
                keep: ("Keep both", { Database.shared.keepBoth(txn.id) }),
                remove: (
                    "Remove this one",
                    {
                        Database.shared.deleteTxn(txn.id); dismiss()
                    }
                ),
                done: {
                    store.reload(); refresh()
                })
        } else if txn.seenCount > 1 && txn.ref == nil {
            DecisionCard(
                text: "This exact SMS arrived \(txn.seenCount) times. Was it more than one payment?",
                keep: ("Count it again", { Database.shared.duplicateTxn(txn.id) }),
                remove: ("No, just once", { Database.shared.markSeenOnce(txn.id) }),
                done: {
                    store.reload(); refresh()
                })
        }
    }

    /// A split bill shows who still owes; tapping opens the split.
    @ViewBuilder
    private var splitCard: some View {
        if let split {
            Button {
                dismiss()
                store.open(.split(split.id))
            } label: {
                HStack(spacing: 12) {
                    IconTile(symbol: "person.2", color: Theme.foreground)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Split with \(split.shares.count) \(split.shares.count == 1 ? "person" : "people")")
                            .font(.subheadline.weight(.medium))
                        Text(
                            "Your share \(Money.format(split.yourShare)) · \(split.shares.count - split.open.count) of \(split.shares.count) paid"
                        )
                        .font(.caption)
                        .foregroundStyle(Theme.label2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.label2)
                }
                .padding(14)
                .panel()
            }
            .buttonStyle(.press)
        }
    }

    private func labels(_ txn: TxnRow) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if txn.payeeKey != nil {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Apply to")
                    Segmented(
                        [(Scope.payment, "This one"), (Scope.amount, "Every \(Money.format(txn.amount))"), (Scope.payee, "Every payment")],
                        selection: Binding(get: { scope }, set: { switchScope($0) }))
                    Text(scopeHint(txn)).font(.caption).foregroundStyle(Theme.label2)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Name")
                TextField("", text: $name, prompt: Text(txn.smsName ?? txn.name).foregroundStyle(Theme.muted))
                    .field()
                    .onSubmit { saveText() }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Category")
                CategoryPicker(selection: $category) { _ in save(name: nil) }
            }
        }
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Note")
            TextField("", text: $note, prompt: Text("Anything to remember").foregroundStyle(Theme.muted), axis: .vertical)
                .lineLimit(1...4)
                .padding(.vertical, 10)
                .field()
                .onSubmit { saveText() }
        }
    }

    /// Custom bindings write only on your taps, never when the sheet loads its values.
    private func toggles(_ txn: TxnRow) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Debt").font(.subheadline.weight(.medium))
                Segmented(
                    [(0, "No"), (1, "Lent"), (2, "Borrowed")],
                    selection: Binding(
                        get: { debt },
                        set: {
                            debt = $0; Database.shared.updateTxn(txn.id, debt: $0); store.reload()
                        }))
                Text(
                    debt == 1
                        ? "Money you gave that comes back; their repayments go here too."
                        : debt == 2 ? "Money you took that you return; your repayments go here too." : "Not part of a loan either way."
                )
                .font(.caption).foregroundStyle(Theme.label2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            Divider().overlay(Theme.border)
            ToggleRow(
                title: "Hide from totals", detail: "Still listed, but not counted as spending or income",
                isOn: Binding(
                    get: { hidden },
                    set: {
                        hidden = $0; Database.shared.updateTxn(txn.id, hidden: $0); store.reload()
                    }))
        }
        .panel(fill: Theme.fill)
    }

    private func details(_ txn: TxnRow) -> some View {
        VStack(spacing: 0) {
            InfoRow(label: "Account", value: txn.account)
            if txn.channel != "Bank" { InfoRow(label: "Paid by", value: txn.channel) }
            if let vpa = txn.vpa { InfoRow(label: "UPI ID", value: vpa, mono: true) }
            if let ref = txn.ref { InfoRow(label: "Reference", value: ref, mono: true) }
            if txn.sharedOut > 0 { InfoRow(label: "Counted as spending", value: Money.format(txn.amount - txn.sharedOut)) }
            if txn.kind != .normal || txn.shareId != nil { InfoRow(label: "Counted as", value: kindLabel(txn)) }
        }
        .panel(fill: Theme.fill)
    }

    private func actions(_ txn: TxnRow) -> some View {
        FlowLayout {
            if !txn.isCredit && txn.kind == .normal && split == nil {
                GhostButton(title: "Split bill", systemImage: "person.2") { splitting = true }
            }
            if !txn.isCredit {
                GhostButton(title: "Repeat monthly", systemImage: "calendar") { planning = true }
            }
            if let key = txn.payeeKey {
                GhostButton(title: "All payments to \(payeeLabel(txn, max: 16))", systemImage: "list.bullet") {
                    dismiss()
                    store.open(.payee(key))
                }
            }
        }
    }

    private func originalSMS(_ raw: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Original SMS")
            Text(raw)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(Theme.muted)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .panel(fill: Theme.fill)
        }
    }

    // MARK: Helpers

    private func kindLabel(_ txn: TxnRow) -> String {
        if txn.shareId != nil { return "Split repayment (not income)" }
        return switch txn.kind {
        case .normal: "Spending"
        case .refund: "Refund (reduces spending)"
        case .transfer: "Transfer (not spending)"
        case .reversed: "Reversed (cancels out)"
        }
    }

    private func payeeLabel(_ txn: TxnRow, max length: Int) -> String {
        let name = txn.payeeKey.flatMap(Database.shared.payeeName) ?? txn.name
        let display = name.displayName
        return display.count > length ? String(display.prefix(length - 1)) + "…" : display
    }

    private func scopeHint(_ txn: TxnRow) -> String {
        let who = payeeLabel(txn, max: 24)
        return switch scope {
        case .payment: "Only this payment."
        case .amount:
            "Every \(Money.format(txn.amount)) payment to \(who), past and future. Handy when one payee means two things, like your recharge and your mother's."
        case .payee: "Every payment to \(who), past and future."
        }
    }

    // MARK: Loading and saving

    private func load() {
        refresh()
        guard let txn else { return }
        let db = Database.shared
        let ownOverride = txn.title != nil || db.ownCategory(txn.id) != nil
        if let key = txn.payeeKey, !ownOverride {
            scope = db.rule(payee: key, amount: txn.amount) != nil ? .amount : .payee
        } else {
            scope = .payment
        }
        loadScopeValues()
        note = txn.note ?? ""
        debt = txn.debtKind
        hidden = txn.hidden
    }

    /// Re-reads the payment and its split without touching what you're typing.
    private func refresh() {
        guard let fresh = Database.shared.txn(txnId) else {
            dismiss()
            return
        }
        txn = fresh
        split = Database.shared.split(forTxn: txnId)
    }

    /// Shows the name and category stored at the chosen scope.
    private func loadScopeValues() {
        guard let txn else { return }
        let db = Database.shared
        switch (scope, txn.payeeKey) {
        case (.amount, let key?):
            let rule = db.rule(payee: key, amount: txn.amount)
            name = rule?.title ?? ""
            category = rule?.categoryId
        case (.payee, let key?):
            name = db.payeeMapName(key) ?? ""
            category = db.payeeCategory(key)
        default:
            name = txn.title ?? ""
            category = txn.categoryId
        }
    }

    private func switchScope(_ new: Scope) {
        saveText()
        scope = new
        loadScopeValues()
    }

    /// Writes the name (when given) and category at the chosen scope. Wider scopes clear this payment's own
    /// override so the rule or payee map shows through.
    private func save(name newName: String?) {
        guard let txn else { return }
        let db = Database.shared
        let trimmed = newName?.trimmingCharacters(in: .whitespaces)
        switch (scope, txn.payeeKey) {
        case (.amount, let key?):
            let existing = db.rule(payee: key, amount: txn.amount)?.title
            let title = trimmed.map { $0.isEmpty ? nil : $0 } ?? existing
            db.setRule(payee: key, amount: txn.amount, category: category, title: title)
            db.updateTxn(txn.id, category: nil)
            db.updateTxn(txn.id, title: nil)
        case (.payee, let key?):
            if let trimmed { db.setPayeeName(key, trimmed.isEmpty ? nil : trimmed) }
            db.setPayeeCategory(key, category)
            db.updateTxn(txn.id, category: nil)
            db.updateTxn(txn.id, title: nil)
        default:
            if let trimmed { db.updateTxn(txn.id, title: trimmed.isEmpty ? nil : trimmed) }
            db.updateTxn(txn.id, category: category)
        }
        store.reload()
        refresh()
    }

    /// Text fields commit on return, when switching scope, and when the sheet closes.
    private func saveText() {
        guard let txn else { return }
        let db = Database.shared
        let stored: String?
        switch (scope, txn.payeeKey) {
        case (.amount, let key?): stored = db.rule(payee: key, amount: txn.amount)?.title
        case (.payee, let key?): stored = db.payeeMapName(key)
        default: stored = txn.title
        }
        if name.trimmingCharacters(in: .whitespaces) != (stored ?? "") { save(name: name) }
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if n != (txn.note ?? "") {
            db.updateTxn(txn.id, note: n.isEmpty ? nil : n)
            store.reload()
        }
    }
}

/// A yes/no question about a possible duplicate.
private struct DecisionCard: View {
    let text: String
    let keep: (String, () -> Void)
    let remove: (String, () -> Void)
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(text, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Theme.warning)
            HStack(spacing: 8) {
                GhostButton(title: keep.0) {
                    keep.1(); done()
                }
                GhostButton(title: remove.0) {
                    remove.1(); done()
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(fill: Theme.warning.opacity(0.08), stroke: Theme.warning.opacity(0.3))
    }
}
