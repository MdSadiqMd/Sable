import SwiftUI

/// Payments you make every month (rent, money home). Each is marked paid when a payment to the same
/// person arrives that month, and reminds you on its due day until then.
struct PlansView: View {
    @Environment(Store.self) private var store
    @State private var plans: [PlanRow] = []
    @State private var editing: PlanRow?
    @State private var adding = false
    private let month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now

    private var active: [PlanRow] { plans.filter(\.active) }
    private var due: Int64 { active.filter { !$0.paid }.reduce(0) { $0 + $1.amount } }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Monthly") {
                AddButton(label: "New monthly payment") { adding = true }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if plans.isEmpty {
                        EmptyState(
                            symbol: "calendar",
                            title: "Payments you make every month",
                            message:
                                "Rent, money you send home, a maid or a tutor. Each one ticks itself off when the payment arrives, and reminds you on the due day until then. Tip: open a past payment and tap Repeat monthly.",
                            action: ("Add monthly payment", { adding = true }))
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Still to pay in \(month.formatted(.dateTime.month(.wide)))").font(.footnote).foregroundStyle(Theme.label2)
                            AmountText(paise: due, size: 40)
                            Text("\(active.filter(\.paid).count) of \(active.count) paid").font(.footnote).foregroundStyle(Theme.muted)
                            ProgressBar(
                                fraction: Double(active.filter(\.paid).count) / Double(max(1, active.count)),
                                color: due == 0 ? Theme.success : Theme.primary
                            )
                            .padding(.top, 6)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(spacing: 8) {
                            ForEach(plans) { plan in
                                Button {
                                    editing = plan
                                } label: {
                                    row(plan)
                                }.buttonStyle(.press)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .task(id: store.version) {
            let fresh = Database.shared.plans(month: month)
            withAnimation(Theme.quick) { plans = fresh }
        }
        .sheet(item: $editing) { PlanSheet(plan: $0) }
        .sheet(isPresented: $adding) { PlanSheet(plan: nil) }
    }

    private func row(_ plan: PlanRow) -> some View {
        let dueDate = plan.due(in: month)
        let overdue = plan.active && !plan.paid && dueDate < Calendar.current.startOfDay(for: .now)
        let date = dueDate.formatted(.dateTime.day().month(.abbreviated))
        let status = !plan.active ? "Paused" : plan.paid ? "Paid" : overdue ? "Overdue since \(date)" : "Due \(date)"
        return HStack(spacing: 12) {
            DateTile(date: dueDate, tint: overdue ? Theme.error : Theme.foreground)
                .opacity(plan.active && !plan.paid ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 3) {
                Text(plan.title).font(.body.weight(.semibold)).lineLimit(1).opacity(plan.active ? 1 : 0.5)
                Text(status).font(.caption).foregroundStyle(overdue ? Theme.error : Theme.label2)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.format(plan.amount)).font(.body.weight(.semibold)).monospacedDigit()
                if plan.paid {
                    Label("Paid", systemImage: "checkmark").font(.caption.weight(.medium)).foregroundStyle(Theme.success)
                        .labelStyle(.titleAndIcon)
                }
            }
        }
        .cell()
    }
}
