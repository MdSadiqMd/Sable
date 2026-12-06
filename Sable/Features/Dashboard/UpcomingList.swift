import SwiftUI

struct Upcoming: Identifiable {
    let id: String
    let title: String
    let detail: String
    let amount: Int64?
    let date: Date

    /// Unpaid monthly plans and AutoPays expected by `until` (default: the next 10 days), plus any overdue.
    static func load(month: Date, until horizon: Date = .now.addingTimeInterval(10 * 86_400)) -> [Upcoming] {
        let db = Database.shared
        let today = Calendar.current.startOfDay(for: .now)
        let plans = db.plans(month: month).filter { $0.active && !$0.paid }.map {
            Upcoming(id: "p\($0.id)", title: $0.title, detail: "Monthly payment", amount: $0.amount, date: $0.due(in: month))
        }
        let autopays = db.mandates().compactMap { m -> Upcoming? in
            guard m.status == "active", let next = m.expectedNext, next >= today else { return nil }
            return Upcoming(id: "m\(m.id)", title: m.name, detail: "AutoPay", amount: m.amount, date: next)
        }
        return (plans + autopays).filter { $0.date <= horizon }.sorted { $0.date < $1.date }
    }
}

struct UpcomingList: View {
    let items: [Upcoming]
    @Environment(Store.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Due soon")
            VStack(spacing: 8) {
                ForEach(items) { item in
                    let overdue = item.date < Calendar.current.startOfDay(for: .now)
                    Button {
                        store.go(item.id.hasPrefix("m") ? .autopays : .plans)
                    } label: {
                        HStack(spacing: 12) {
                            DateTile(date: item.date, tint: overdue ? Theme.error : Theme.foreground)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title.displayName).font(.body.weight(.semibold)).lineLimit(1)
                                Text("\(item.detail) · \(Self.dueText(item.date))")
                                    .font(.subheadline)
                                    .foregroundStyle(overdue ? Theme.error : Theme.label2)
                            }
                            Spacer(minLength: 8)
                            if let amount = item.amount {
                                Text(Money.format(amount)).font(.body.weight(.semibold)).monospacedDigit()
                            }
                        }
                        .cell()
                        .contentShape(.rect)
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    static func dueText(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "today" }
        if cal.isDateInTomorrow(date) { return "tomorrow" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: date)).day ?? 0
        return days < 0 ? "overdue by \(-days) day\(days == -1 ? "" : "s")" : "in \(days) days"
    }
}
