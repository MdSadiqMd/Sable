import SwiftUI

/// Create or edit a monthly payment. Linking a payee marks it paid automatically when you pay them.
struct PlanSheet: View {
    let plan: PlanRow?
    var title = ""
    var payeeKey: String?
    var amount: Int64 = 0
    var day = 1
    var category: Int64?
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var titleText = ""
    @State private var amountText = ""
    @State private var dayValue = 1
    @State private var categoryValue: Int64?
    @State private var linked: String?
    @State private var active = true
    @State private var paid = false
    private let month = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .now

    private var invalid: Bool {
        titleText.trimmingCharacters(in: .whitespaces).isEmpty || (Money.paise(amountText) ?? 0) <= 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(plan == nil ? "New monthly payment" : "Monthly payment").font(.headline)
                TextField("", text: $titleText, prompt: Text("Rent, money home…").foregroundStyle(Theme.muted)).field()
                TextField("", text: $amountText, prompt: Text("₹0").foregroundStyle(Theme.muted)).keyboardType(.decimalPad).field()
                options
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Category")
                    CategoryPicker(selection: $categoryValue)
                }
                PrimaryButton(title: "Save", disabled: invalid, action: save)
                if let plan {
                    DestructiveButton(title: "Delete") {
                        Database.shared.deletePlan(plan.id)
                        finish("Deleted")
                    }
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheetStyle()
        .onAppear(perform: load)
    }

    private var options: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Due on day").font(.subheadline)
                Spacer()
                Picker("Day", selection: $dayValue) {
                    ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                }
                .tint(Theme.muted)
                .fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            if let linked {
                Divider().overlay(Theme.border)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Marked paid when you pay").font(.subheadline)
                        Text(Database.shared.payeeName(linked) ?? linked).font(.caption).foregroundStyle(Theme.label2)
                    }
                    Spacer()
                    GhostButton(title: "Unlink") { self.linked = nil }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            Divider().overlay(Theme.border)
            ToggleRow(
                title: "Paid this month",
                detail: linked == nil ? "Tick it yourself, or link a payee to do it automatically" : nil, isOn: $paid)
            Divider().overlay(Theme.border)
            ToggleRow(title: "Remind me", detail: "On the due day at 9 AM, until it's paid", isOn: $active)
        }
        .panel(fill: Theme.fill)
    }

    private func load() {
        titleText = plan?.title ?? title
        let initialAmount = plan?.amount ?? amount
        amountText = initialAmount > 0 ? Money.decimal(initialAmount) : ""
        dayValue = plan?.day ?? day
        categoryValue = plan?.categoryId ?? category
        linked = plan?.payeeKey ?? payeeKey
        active = plan?.active ?? true
        paid = plan?.paid ?? false
    }

    private func save() {
        guard let paise = Money.paise(amountText), paise > 0 else { return }
        let db = Database.shared
        db.savePlan(
            id: plan?.id, title: titleText.trimmingCharacters(in: .whitespaces), payeeKey: linked, amount: paise,
            day: dayValue, category: categoryValue, active: active)
        let id = plan?.id ?? db.lastId
        if paid != (plan?.paid ?? false) { db.markPlanPaid(id, month: month, paid: paid) }
        Task {
            if active { _ = await Reminders.requestPermission() }
            Reminders.sync()
        }
        finish("Saved")
    }

    private func finish(_ message: String) {
        store.reload()
        store.show(message)
        dismiss()
    }
}
