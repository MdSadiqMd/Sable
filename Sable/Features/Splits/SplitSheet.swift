import SwiftUI

/// Split a bill once, here. When you paid (`bill`), friends' parts stop counting as your spending and each gets a
/// UPI link and QR for their exact share; their payment SMS settles it. When someone else paid, you record what
/// you owe and "Pay" opens Google Pay or PhonePe with it filled in.
struct SplitSheet: View {
    var bill: TxnRow?
    var theyPaid = false
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var totalText = ""
    @State private var someoneElsePaid = false
    @State private var people: [SplitPerson] = []
    @State private var recent: [SplitPerson] = []
    @State private var typedName = ""
    @State private var equal = true
    @State private var includeMe = true
    @State private var saved: SplitRow?

    private var total: Int64 { bill?.amount ?? Money.paise(totalText) ?? 0 }

    /// Equal split in exact paise: the remainder goes one paisa at a time to the first people.
    private var shares: [SplitPerson] {
        guard equal, !people.isEmpty else { return people }
        let heads = Int64(people.count) + (includeMe && !someoneElsePaid ? 1 : 0)
        let base = total / heads
        let remainder = Int(total % heads)
        return people.enumerated().map { index, person in
            var p = person
            p.amount = base + (index < remainder ? 1 : 0)
            return p
        }
    }

    private var others: Int64 { shares.reduce(0) { $0 + $1.amount } }
    private var invalid: Bool {
        people.isEmpty || title.trimmingCharacters(in: .whitespaces).isEmpty || total <= 0 || others <= 0
            || (!someoneElsePaid && others > total) || shares.contains { $0.amount <= 0 }
    }

    var body: some View {
        Group {
            if let saved {
                SplitRequests(split: saved) { dismiss() }
            } else {
                form
            }
        }
        .sheetStyle()
        .onAppear {
            title = bill?.name ?? ""
            someoneElsePaid = theyPaid
            recent = Database.shared.recentPeople()
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(someoneElsePaid ? "Someone paid for me" : "Split bill").font(.headline)
                billSection
                peopleSection
                if !people.isEmpty { howSection }
                summary
                PrimaryButton(title: someoneElsePaid ? "Save" : "Save and send requests", disabled: invalid, action: save)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var billSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let bill {
                HStack(spacing: 12) {
                    Avatar(name: bill.name, category: store.category(bill.categoryId))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("You paid").font(.caption).foregroundStyle(Theme.label2)
                        AmountText(paise: bill.amount, size: 22)
                    }
                    Spacer()
                    Text(bill.at.formatted(.dateTime.day().month(.abbreviated))).font(.caption).foregroundStyle(Theme.label2)
                }
                .padding(14)
                .panel(fill: Theme.fill)
            } else {
                if !theyPaid {
                    Segmented([(false, "I paid"), (true, "They paid")], selection: $someoneElsePaid)
                }
                TextField(
                    "", text: $totalText, prompt: Text(someoneElsePaid ? "What you owe, ₹" : "Bill total, ₹").foregroundStyle(Theme.muted)
                )
                .keyboardType(.decimalPad)
                .field()
            }
            TextField("", text: $title, prompt: Text("What for? e.g. Dinner at Meghana").foregroundStyle(Theme.muted)).field()
        }
    }

    private var peopleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(someoneElsePaid ? "Who paid" : "Split with")
            if !people.isEmpty {
                VStack(spacing: 0) {
                    ForEach($people) { $person in personRow($person) }
                }
                .panel()
            }
            HStack(spacing: 8) {
                TextField("", text: $typedName, prompt: Text("Name").foregroundStyle(Theme.muted))
                    .field()
                    .onSubmit(addTyped)
                GhostButton(title: "Contacts", systemImage: "person.crop.circle.badge.plus") {
                    ContactPicker.shared.pick { picked in add(picked) }
                }
            }
            let suggestions = recent.filter { r in !people.contains { $0.vpa == r.vpa } }
            if !suggestions.isEmpty {
                Text("Recently paid").font(.caption).foregroundStyle(Theme.label2)
                FlowLayout {
                    ForEach(suggestions.prefix(8)) { person in
                        Button {
                            add([person])
                        } label: {
                            Text(person.name).font(.footnote).lineLimit(1).fixedSize()
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .panel(fill: Theme.fill, radius: 16)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
        }
    }

    private func personRow(_ person: Binding<SplitPerson>) -> some View {
        let computed = shares.first { $0.id == person.wrappedValue.id }?.amount ?? 0
        return HStack(spacing: 12) {
            Avatar(name: person.wrappedValue.name, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.wrappedValue.name).font(.subheadline).lineLimit(1)
                if let detail = person.wrappedValue.vpa ?? person.wrappedValue.phone {
                    Text(detail).font(.caption2).foregroundStyle(Theme.label2).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if equal && !someoneElsePaid {
                Text(Money.format(computed)).font(.subheadline.weight(.medium)).monospacedDigit()
            } else {
                TextField(
                    "",
                    value: Binding(
                        get: { Double(person.wrappedValue.amount) / 100 }, set: { person.wrappedValue.amount = Int64(($0 * 100).rounded()) }
                    ),
                    format: .number.precision(.fractionLength(0...2)), prompt: Text("₹0")
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 90)
            }
            Button {
                people.removeAll { $0.id == person.wrappedValue.id }
            } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.label2)
                    .frame(width: 24, height: 24).background(Theme.fill, in: .circle)
            }
            .buttonStyle(.press)
            .accessibilityLabel("Remove \(person.wrappedValue.name)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var howSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !someoneElsePaid {
                Segmented([(true, "Equally"), (false, "By amount")], selection: $equal)
                if equal {
                    ToggleRow(title: "Include me", detail: "Off when the bill was only theirs", isOn: $includeMe)
                        .panel(fill: Theme.fill)
                }
            }
        }
    }

    @ViewBuilder
    private var summary: some View {
        if !people.isEmpty && total > 0 {
            if someoneElsePaid {
                SummaryStrip(items: [.init(label: "You owe", paise: others)])
            } else {
                SummaryStrip(items: [
                    .init(label: "You get back", paise: others, sign: "+", color: Theme.success),
                    .init(label: "Your share", paise: max(0, total - others)),
                ])
            }
        }
    }

    // MARK: Actions

    private func add(_ picked: [SplitPerson]) {
        withAnimation(Theme.quick) {
            for person in picked
            where !people.contains(where: { $0.name == person.name && $0.phone == person.phone && $0.vpa == person.vpa }) {
                people.append(person)
            }
        }
    }

    private func addTyped() {
        let name = typedName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        add([SplitPerson(name: name)])
        typedName = ""
    }

    private func save() {
        let db = Database.shared
        let id = db.createSplit(
            txn: someoneElsePaid ? nil : bill?.id, title: title.trimmingCharacters(in: .whitespaces), total: total,
            category: bill?.categoryId, theyOwe: !someoneElsePaid, people: shares)
        store.reload()
        withAnimation(Theme.drawer) { saved = db.split(id) }
    }
}

/// After saving: one request per person (QR + link), or "Pay" when you owe.
struct SplitRequests: View {
    let split: SplitRow
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Saved").font(.headline)
                    Text(
                        split.shares.first?.theyOwe == true
                            ? "Send each person their request. When they pay with any UPI app, the SMS marks their share paid."
                            : "Pay when you're ready. Your payment SMS settles it."
                    )
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                }
                if split.shares.first?.theyOwe == true { UPIIDField() }
                VStack(spacing: 0) {
                    ForEach(split.shares) { ShareLine(share: $0, split: split) }
                }
                .panel()
                PrimaryButton(title: "Done", action: done)
            }
            .padding(20)
        }
    }
}
