import SwiftUI

/// One transaction, laid out like a Phantom activity row: who on the left with what it was underneath, the
/// amount on the right with when underneath. Status ("Repaid", "Split") leads the subtitle in its colour.
struct TxnLine: View {
    let txn: TxnRow
    var showsDay = false
    @Environment(Store.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: txn.name, category: store.category(txn.categoryId), key: txn.vpa)
                .overlay(alignment: .bottomTrailing) { direction }
            VStack(alignment: .leading, spacing: 3) {
                Text(txn.name.displayName).font(.body.weight(.semibold)).lineLimit(1)
                subtitle.font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                let amount = Text(txn.signedAmount)
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(txn.isIncome ? Theme.success : Theme.foreground)
                    .strikethrough(struckOut, color: Theme.label2)
                    .opacity(struckOut ? 0.5 : 1)
                if txn.isPay { PayAmount { amount } } else { amount }
                Text(stamp).font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
            }
        }
        .contentShape(.rect)
    }

    /// "Repaid · Food", "Bills", or the account when there's no category.
    private var subtitle: Text {
        let detail = store.category(txn.categoryId)?.name ?? txn.account
        guard let badge else { return Text(detail) }
        return Text("\(Text(badge.0).foregroundStyle(badge.1)) · \(detail)")
    }

    /// Which way the money went, as a small glyph cut into the avatar's corner: red out, green in, neutral
    /// between your own accounts.
    private var direction: some View {
        let (symbol, color): (String, Color) =
            switch txn.kind {
            case .transfer: ("arrow.left.arrow.right", Theme.muted)
            default: txn.isCredit ? ("arrow.down.left", Theme.success) : ("arrow.up.right", Theme.error)
            }
        return Image(systemName: symbol)
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(color)
            .frame(width: 16, height: 16)
            .background(Theme.surface, in: .circle)
            .offset(x: 3, y: 3)
    }

    /// Reversed and hidden payments are listed but don't count.
    private var struckOut: Bool { txn.kind == .reversed || txn.hidden }

    private var badge: (String, Color)? {
        if txn.dupOf != nil { return ("Duplicate?", Theme.warning) }
        if txn.salaryMonth != nil, !txn.isCredit { return ("Set aside", Theme.muted) }
        if txn.debt { return (txn.debtKind == 1 ? "Lent" : "Borrowed", Theme.primary) }
        if txn.shareId != nil { return ("Repaid", Theme.success) }
        if txn.sharedOut > 0 { return ("Split", Theme.primary) }
        switch txn.kind {
        case .refund: return ("Refund", Theme.success)
        case .transfer: return ("Transfer", Theme.muted)
        case .reversed: return ("Reversed", Theme.muted)
        case .normal: return txn.mandateId != nil ? ("AutoPay", Theme.muted) : nil
        }
    }

    private var stamp: String {
        showsDay && !Calendar.current.isDateInToday(txn.at)
            ? txn.at.formatted(.dateTime.day().month(.abbreviated))
            : txn.at.formatted(date: .omitted, time: .shortened)
    }
}
