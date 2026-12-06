import SwiftUI

/// Everything that needs a decision. Nothing is ever dropped silently.
struct ReviewView: View {
    @Environment(Store.self) private var store
    @State private var unread: [RawRow] = []
    @State private var duplicates: [TxnRow] = []
    @State private var repeated: [TxnRow] = []
    @State private var skipped: [RawRow] = []
    @State private var selected: TxnRow?
    @State private var whoPaid: [(txn: TxnRow, shares: [ShareRow])] = []
    @State private var toLabel: [ReviewPayee] = []
    @State private var showAllToLabel = false

    enum Item: Identifiable {
        case raw(RawRow)
        case txn(TxnRow)

        var id: String {
            switch self {
            case .raw(let r): "r\(r.id)"
            case .txn(let t): "t\(t.id)"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Review") {
                if !unread.isEmpty {
                    GhostButton(title: "Re-read all") {
                        let recovered = Ingest.reparsePending()
                        store.reload()
                        store.show(recovered == 0 ? "Still unreadable. These formats need a parser rule." : "\(recovered) recorded")
                    }
                }
            }
            List {
                if unread.isEmpty && duplicates.isEmpty && repeated.isEmpty && whoPaid.isEmpty && toLabel.isEmpty {
                    Text("All clear. Skipped messages are below.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                section("Couldn't read", unread.map(Item.raw))
                if !whoPaid.isEmpty { whoPaidSection }
                if !toLabel.isEmpty { labelSection }
                section("Possible duplicates: same amount minutes apart", duplicates.map(Item.txn))
                section("Same SMS arrived again", repeated.map(Item.txn))
                section("Skipped", skipped.map(Item.raw))
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .task(id: store.version) {
            let db = Database.shared
            unread = db.rawMessages(status: "review")
            duplicates = db.possibleDuplicates()
            whoPaid = db.unmatchedRepayments()
            toLabel = db.reviewPayees()
            repeated = db.repeatedSMS()
            skipped = db.rawMessages(status: "ignored")
        }
        .sheet(item: $selected) { TransactionSheet(txnId: $0.id) }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Item]) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { item in
                    Group {
                        switch item {
                        case .raw(let raw): rawCard(raw)
                        case .txn(let txn):
                            Button {
                                selected = txn
                            } label: {
                                TxnLine(txn: txn, showsDay: true).cell()
                            }
                            .buttonStyle(.press)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } header: {
                SectionLabel(title)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.background)
                    .listRowInsets(EdgeInsets())
            }
            .listSectionSeparator(.hidden)
        }
    }

    private func rawCard(_ row: RawRow) -> some View {
        let unreadable = row.status == "review"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Badge(text: unreadable ? "Couldn't read" : "Skipped", color: unreadable ? Theme.warning : Theme.muted)
                if let note = row.note { Text(note).font(.caption).foregroundStyle(Theme.label2).lineLimit(1) }
                Spacer(minLength: 8)
                Text(row.at.formatted(.dateTime.day().month(.abbreviated).hour().minute())).font(.caption).foregroundStyle(Theme.label2)
            }
            Text(row.body)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(Theme.foreground.opacity(0.85))
                .textSelection(.enabled)
        }
        .padding(12)
        .panel()
        .swipeActions {
            Button("Delete", role: .destructive) {
                Database.shared.deleteRaw(row.id)
                store.reload()
            }
            Button("Read again") {
                let outcome = Ingest.reprocess(row)
                store.reload()
                store.show(outcome.message)
            }
            .tint(Theme.primary)
        }
    }

    /// Money in that equals someone's open split share but didn't name who sent it. One tap settles it, and Sable
    /// remembers that UPI ID for that person next time.
    private var whoPaidSection: some View {
        Section {
            ForEach(whoPaid, id: \.txn.id) { item in
                VStack(alignment: .leading, spacing: 10) {
                    TxnLine(txn: item.txn, showsDay: true)
                    Text("Is this a split repayment? Who sent it?").font(.caption).foregroundStyle(Theme.label2)
                    FlowLayout {
                        ForEach(item.shares) { share in
                            GhostButton(title: share.name, systemImage: "checkmark") {
                                Database.shared.settleShare(share.id, txn: item.txn.id)
                                store.reload()
                                store.show("\(share.name)'s share marked paid")
                            }
                        }
                    }
                }
                .padding(12)
                .panel()
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        } header: {
            SectionLabel("Who paid?")
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.background)
                .listRowInsets(EdgeInsets())
        }
        .listSectionSeparator(.hidden)
    }

    /// Imported payees Sable couldn't label, biggest money first. One choice on the payee's page labels every
    /// payment to or from them, past and future; swipe to leave one uncategorised.
    private var labelSection: some View {
        Section {
            ForEach(showAllToLabel ? toLabel : Array(toLabel.prefix(25))) { payee in
                Button {
                    store.open(.payee(payee.key))
                } label: {
                    HStack(spacing: 12) {
                        Avatar(name: payee.name, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(payee.name.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(
                                "\(payee.count) payment\(payee.count == 1 ? "" : "s") · \(payee.credits == payee.count ? "received" : payee.credits == 0 ? "paid" : "both ways") · last \(payee.last.shortDay)"
                            )
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(Money.format(payee.total)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    .cell()
                }
                .buttonStyle(.press)
                .swipeActions {
                    Button("Leave") {
                        Database.shared.setAsideReview(payee.key)
                        store.reload()
                    }
                    .tint(Theme.raised)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            if toLabel.count > 25 && !showAllToLabel {
                Button("Show all \(toLabel.count)") { withAnimation(Theme.quick) { showAllToLabel = true } }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                SectionLabel("Needs a category · \(toLabel.count)")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background)
            .listRowInsets(EdgeInsets())
        }
        .listSectionSeparator(.hidden)
    }
}
