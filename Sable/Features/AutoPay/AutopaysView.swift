import SwiftUI

/// AutoPay mandates found in SMS: created, upcoming ("will be debited"), paused, cancelled, and each charge.
struct AutopaysView: View {
    @Environment(Store.self) private var store
    @State private var mandates: [MandateRow] = []
    @State private var showCancelled = false

    private var active: [MandateRow] { mandates.filter { $0.status == "active" } }
    private var monthly: Int64 { active.reduce(0) { $0 + Int64((Double($1.amount ?? 0) * $1.monthlyShare).rounded()) } }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "AutoPay")
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    summary
                    if mandates.isEmpty {
                        Text("AutoPays show up once your bank texts about one.")
                            .font(.footnote)
                            .foregroundStyle(Theme.label2)
                    }
                    if !active.isEmpty { MonthStrip(mandates: active) }
                    group("Active", status: "active")
                    group("Paused", status: "paused")
                    cancelled
                    Text(
                        "Cancel in PhonePe, Google Pay or your bank app; Sable updates from the bank's SMS."
                    )
                    .font(.footnote)
                    .foregroundStyle(Theme.label2)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .task(id: store.version) {
            let fresh = Database.shared.mandates()
            withAnimation(Theme.quick) { mandates = fresh }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("AutoPays cost you").font(.footnote).foregroundStyle(Theme.label2)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                AmountText(paise: monthly, size: 36)
                Text("/ month").font(.subheadline).foregroundStyle(Theme.label2)
            }
            Text("\(active.count) active · \(Money.format(monthly * 12)) a year").font(.subheadline).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    @ViewBuilder
    private func group(_ title: String, status: String) -> some View {
        let rows = mandates.filter { $0.status == status }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(title)
                VStack(spacing: 8) {
                    ForEach(rows) { m in
                        Button {
                            store.open(.autopay(m.id))
                        } label: {
                            MandateLine(mandate: m)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
        }
    }

    /// Cancelled ones are history: folded away behind one row.
    @ViewBuilder
    private var cancelled: some View {
        let rows = mandates.filter { $0.status == "cancelled" }
        if !rows.isEmpty {
            VStack(spacing: 8) {
                Button {
                    withAnimation(Theme.quick) { showCancelled.toggle() }
                } label: {
                    HStack {
                        Text("Cancelled").font(.subheadline.weight(.semibold))
                        Text("\(rows.count)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.muted)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.label2)
                            .rotationEffect(.degrees(showCancelled ? 180 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityValue(showCancelled ? "Shown" : "Hidden")
                if showCancelled {
                    ForEach(rows) { m in
                        Button {
                            store.open(.autopay(m.id))
                        } label: {
                            MandateLine(mandate: m)
                        }
                        .buttonStyle(.press)
                        .opacity(0.7)
                    }
                    .transition(.opacity)
                }
            }
        }
    }
}

/// This month's AutoPay money as one bar: how much has gone and how much is still to leave, and when next.
private struct MonthStrip: View {
    let mandates: [MandateRow]

    var body: some View {
        let cal = Calendar.current
        let month = cal.dateInterval(of: .month, for: .now) ?? DateInterval(start: .now, duration: 0)
        let charged = mandates.filter { $0.lastDebitAt.map(month.contains) ?? false }.reduce(0) { $0 + ($1.amount ?? 0) }
        let pending = mandates.filter { m in
            !(m.lastDebitAt.map(month.contains) ?? false) && (m.expectedNext.map(month.contains) ?? false)
        }
        let left = pending.reduce(0) { $0 + ($1.amount ?? 0) }
        let next = pending.compactMap(\.expectedNext).min()
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(left > 0 ? "\(Money.format(left)) to go this month" : "All charged this month")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Spacer()
                if let next { Text("Next \(next.shortDay)").font(.footnote).foregroundStyle(Theme.muted) }
            }
            ProgressBar(fraction: Double(charged) / Double(max(1, charged + left)), color: Theme.success)
            Text("\(Money.format(charged)) of \(Money.format(charged + left)) charged")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.label2)
        }
        .cell()
    }
}
