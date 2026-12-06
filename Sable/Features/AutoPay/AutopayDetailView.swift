import SwiftUI

/// One AutoPay: status you can override, schedule, name, and every charge linked to it.
struct AutopayDetailView: View {
    let id: Int64
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var mandate: MandateRow?
    @State private var charges: [TxnRow] = []
    @State private var name = ""
    @State private var selected: TxnRow?
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: mandate?.name.displayName ?? "AutoPay", back: true)
            if let mandate {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        summary(mandate)
                        statusPicker(mandate)
                        schedule(mandate)
                        VStack(alignment: .leading, spacing: 8) {
                            SectionLabel("Name")
                            TextField("", text: $name, prompt: Text(mandate.name.displayName).foregroundStyle(Theme.muted))
                                .field()
                                .onSubmit(saveName)
                        }
                        if !charges.isEmpty { chargeList }
                        DestructiveButton(title: "Remove from list") { confirmDelete = true }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .task(id: store.version) { load() }
        .onDisappear(perform: saveName)
        .sheet(item: $selected) { TransactionSheet(txnId: $0.id) }
        .confirmationDialog("Remove this AutoPay? Its payments stay.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                Database.shared.deleteMandate(id)
                store.reload()
                dismiss()
            }
        }
    }

    private func summary(_ mandate: MandateRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Avatar(name: mandate.name, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(mandate.name.displayName).font(.headline).lineLimit(1)
                    MandateStatus(status: mandate.status)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let amount = mandate.amount { AmountText(paise: amount, size: 36) }
                Text(MandateStatus.per(mandate.frequency)).font(.subheadline).foregroundStyle(Theme.label2)
            }
            Text(mandate.account ?? "Account unknown")
                .font(.footnote)
                .foregroundStyle(Theme.label2)
            if mandate.looksStale {
                Label(
                    "The expected charge hasn't come. If you cancelled it in your UPI app, mark it cancelled.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.footnote)
                .foregroundStyle(Theme.warning)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private func statusPicker(_ mandate: MandateRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Status")
            Segmented(
                [("active", "Active"), ("paused", "Paused"), ("cancelled", "Cancelled")],
                selection: Binding(get: { mandate.status }, set: { setStatus($0) }))
            Text(
                "Updated \(mandate.statusAt.dayLabel.lowercasedFirstIfRelative) at \(mandate.statusAt.formatted(date: .omitted, time: .shortened)). A newer SMS from your bank overrides this."
            )
            .font(.footnote)
            .foregroundStyle(Theme.label2)
        }
    }

    private func schedule(_ mandate: MandateRow) -> some View {
        VStack(spacing: 0) {
            if let next = mandate.expectedNext, mandate.status == "active" {
                InfoRow(label: "Next charge", value: next.shortDay)
            }
            if let last = mandate.lastDebitAt {
                InfoRow(label: "Last charged", value: last.shortDay)
            }
            InfoRow(
                label: "Charged so far",
                value: "\(Money.format(mandate.charged)) over \(mandate.charges) charge\(mandate.charges == 1 ? "" : "s")")
        }
        .panel()
    }

    private var chargeList: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Charges")
            VStack(spacing: 8) {
                ForEach(charges) { txn in
                    Button {
                        selected = txn
                    } label: {
                        TxnLine(txn: txn, showsDay: true).cell()
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    private func load() {
        mandate = Database.shared.mandates().first { $0.id == id }
        charges = Database.shared.txns(TxnFilter(mandate: id, limit: 100))
        name = mandate?.name ?? ""
    }

    private func setStatus(_ status: String) {
        Database.shared.setMandateStatus(id, status)
        store.reload()
        store.show("Marked \(status)")
    }

    private func saveName() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != mandate?.name else { return }
        Database.shared.renameMandate(id, trimmed)
        store.reload()
    }
}
