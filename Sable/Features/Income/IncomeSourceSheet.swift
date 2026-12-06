import SwiftUI

/// Add or change one income source: its name, whether it's your salary, the account it's paid into, and its
/// pay before tax with the tax taken off. A change applies from the month you pick, keeping earlier months as
/// they were, so the history shows when it changed.
struct IncomeSourceSheet: View {
    let source: IncomeSource?
    let book: IncomeBook
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var isSalary: Bool
    @State private var accountId: Int64?
    @State private var gross: String
    @State private var tax: String
    @State private var from: Int
    @State private var note = ""
    @State private var confirmDelete = false

    init(source: IncomeSource?, book: IncomeBook) {
        self.source = source
        self.book = book
        let now = Date.now.monthKey
        let rate = source.flatMap { book.rate($0.id, in: now) }
        _name = State(initialValue: source?.name ?? "")
        _isSalary = State(initialValue: source?.isSalary ?? !book.sources.contains(where: \.isSalary))
        _accountId = State(initialValue: source?.accountId)
        _gross = State(initialValue: rate.map { Self.text($0.gross) } ?? "")
        _tax = State(initialValue: rate.map { Self.text($0.tax) } ?? "")
        _from = State(initialValue: now)
    }

    private var grossPaise: Int64? { gross.isEmpty ? nil : Money.paise(gross) }
    private var taxPaise: Int64 { Money.paise(tax) ?? 0 }
    private var history: [IncomeRate] { book.rates.filter { $0.sourceId == source?.id }.sorted { $0.start > $1.start } }
    private var invalid: Bool {
        name.trimmingCharacters(in: .whitespaces).isEmpty || grossPaise == nil || (!tax.isEmpty && Money.paise(tax) == nil)
            || taxPaise > (grossPaise ?? 0)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(source?.name ?? "New income").font(.headline)
                TextField("", text: $name, prompt: Text("Name, e.g. Salary, Freelance, Rent").foregroundStyle(Theme.muted)).field()

                VStack(spacing: 0) {
                    ToggleRow(title: "This is my salary", detail: "Shown first, and marks the account it lands in", isOn: $isSalary)
                    Divider().overlay(Theme.border)
                    accountRow
                }
                .panel(fill: Theme.fill)

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Each month")
                    HStack(spacing: 10) {
                        amountField("Before tax", text: $gross)
                        amountField("Tax deducted", text: $tax)
                    }
                    Text(
                        grossPaise.map {
                            "Take-home \(Money.format($0 - taxPaise)) a month" + (taxPaise > $0 ? " (tax is more than pay)" : "")
                        }
                            ?? "Enter pay before tax; the tax your employer deducts goes on the right."
                    )
                    .font(.footnote)
                    .foregroundStyle(taxPaise > (grossPaise ?? .max) ? Theme.error : Theme.muted)
                    MonthField(title: source == nil ? "Starting" : "Applies from", value: $from)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .panel(fill: Theme.fill)
                    if source != nil {
                        TextField("", text: $note, prompt: Text("Why it changed, e.g. Raise, New tax regime").foregroundStyle(Theme.muted))
                            .field()
                    }
                }

                PrimaryButton(title: "Save", disabled: invalid, action: save)

                if !history.isEmpty { historySection }

                if source != nil {
                    Button("Delete this income", role: .destructive) { confirmDelete = true }
                        .font(.subheadline)
                        .foregroundStyle(Theme.error)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheetStyle([.large])
        .confirmationDialog(
            "Delete \(source?.name ?? "")? Its whole history goes too.", isPresented: $confirmDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let id = source?.id { Database.shared.deleteIncomeSource(id) }
                store.reload()
                dismiss()
            }
        }
    }

    private var accountRow: some View {
        let selected = store.accounts.first { $0.id == accountId }
        return Menu {
            Button("Not set") { accountId = nil }
            ForEach(store.accounts.filter { !$0.isCard }) { account in Button(account.title) { accountId = account.id } }
        } label: {
            HStack(spacing: 10) {
                Text("Paid into").font(.subheadline).foregroundStyle(Theme.foreground)
                Spacer(minLength: 8)
                if let selected { BankLogo(bank: selected.bank, size: 20) }
                Text(selected?.title ?? "Not set").font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1).fixedSize()
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(Theme.label2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
    }

    private func amountField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.label2)
            TextField("", text: text, prompt: Text("₹0").foregroundStyle(Theme.muted))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .keyboardType(.decimalPad)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(fill: Theme.fill, stroke: Theme.input, radius: Theme.radius)
    }

    /// Every pay change for this source, newest first. Removing one lets the one before it carry on.
    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("History")
            VStack(spacing: 0) {
                ForEach(Array(history.enumerated()), id: \.element) { index, rate in
                    if index > 0 { Divider().overlay(Theme.border) }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("From \((Date(monthKey: rate.start) ?? .now).formatted(.dateTime.month(.abbreviated).year()))")
                                .font(.subheadline.weight(.medium))
                            Text(
                                [rate.gross == 0 ? "Stopped" : "\(Money.format(rate.gross)) − \(Money.format(rate.tax)) tax", rate.note]
                                    .compactMap { $0 }.joined(separator: " · ")
                            )
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(Money.format(rate.gross - rate.tax)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        if history.count > 1 {
                            Button {
                                Database.shared.deleteIncomeRate(source: rate.sourceId, start: rate.start)
                                store.reload()
                                dismiss()
                            } label: {
                                Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(Theme.label2).frame(
                                    width: 28, height: 28)
                            }
                            .accessibilityLabel("Remove this change")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            .panel(fill: Theme.fill)
        }
    }

    private func save() {
        guard let gross = grossPaise else { return }
        let db = Database.shared
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        db.transaction {
            let id = db.saveIncomeSource(id: source?.id, name: trimmed, isSalary: isSalary, accountId: accountId)
            // Only a real change becomes a new entry in the history.
            let current = source.flatMap { book.rate($0.id, in: from) }
            if current?.gross != gross || current?.tax != taxPaise || current?.start == from {
                let why = note.trimmingCharacters(in: .whitespaces)
                db.saveIncomeRate(
                    IncomeRate(
                        sourceId: id, start: from, gross: gross, tax: taxPaise,
                        note: why.isEmpty ? current?.start == from ? current?.note : nil : why))
            }
        }
        store.reload()
        store.show("Income saved")
        dismiss()
    }

    static func text(_ paise: Int64) -> String { paise % 100 == 0 ? String(paise / 100) : Money.decimal(paise) }
}
