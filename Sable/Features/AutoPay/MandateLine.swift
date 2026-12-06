import SwiftUI

/// One AutoPay. An active one leads with its next charge date, since "when does money leave" is the question;
/// paused and cancelled ones lead with their state. Amount on the right, with how soon underneath.
struct MandateLine: View {
    let mandate: MandateRow

    var body: some View {
        HStack(spacing: 12) {
            leading
            VStack(alignment: .leading, spacing: 3) {
                Text(mandate.name.displayName).font(.body.weight(.semibold)).lineLimit(1)
                Text(subtitle).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                if let amount = mandate.amount {
                    Text(Money.format(amount)).font(.body.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(mandate.status == "active" ? Theme.foreground : Theme.muted)
                }
                if let when { Text(when.text).font(.subheadline).foregroundStyle(when.color) }
            }
        }
        .cell()
    }

    @ViewBuilder
    private var leading: some View {
        if mandate.status == "active", let next = mandate.expectedNext, !mandate.looksStale {
            DateTile(date: next)
        } else {
            Image(systemName: mandate.status == "paused" ? "pause.fill" : mandate.status == "cancelled" ? "xmark" : "questionmark")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(mandate.looksStale ? Theme.warning : Theme.muted)
                .frame(width: 40, height: 40)
                .background(Color.white.opacity(0.07), in: .rect(cornerRadius: 11))
        }
    }

    /// "Monthly · HDFC ••4321", or the state with its date for paused and cancelled ones.
    private var subtitle: String {
        let since = mandate.statusAt.shortDay
        switch mandate.status {
        case "paused": return "Paused since \(since)"
        case "cancelled": return "Cancelled \(since)"
        default:
            return [MandateStatus.frequency(mandate.frequency), mandate.account].compactMap { $0 }.joined(separator: " · ")
        }
    }

    private var when: (text: String, color: Color)? {
        guard mandate.status == "active" else { return nil }
        if mandate.looksStale { return ("Late · cancelled?", Theme.warning) }
        guard let next = mandate.expectedNext else { return nil }
        let due = UpcomingList.dueText(next)
        return (due.prefix(1).uppercased() + due.dropFirst(), Theme.muted)
    }
}

/// Status pill and wording shared by the list and the detail screen.
struct MandateStatus: View {
    let status: String

    var body: some View {
        Badge(text: status.capitalized, color: color)
    }

    private var color: Color {
        switch status {
        case "active": Theme.success
        case "paused": Theme.warning
        default: Theme.muted
        }
    }

    /// "/ month", "/ year", "per charge" for the amount's suffix.
    static func per(_ value: String?) -> String {
        switch (value ?? "monthly").lowercased() {
        case "monthly": "/ month"
        case "yearly", "annually": "/ year"
        case "weekly": "/ week"
        case "daily": "/ day"
        case "quarterly": "/ quarter"
        case "fortnightly": "/ fortnight"
        case "half yearly", "half-yearly": "/ 6 months"
        default: "per charge"
        }
    }

    static func frequency(_ value: String?) -> String {
        (value ?? "monthly").replacingOccurrences(of: "as presented", with: "when charged").capitalized
    }
}
