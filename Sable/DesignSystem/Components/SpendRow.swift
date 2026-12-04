import SwiftUI

/// A compact ranked spending row, used wherever categories or places are compared. The cell itself is the bar:
/// a flat tint fills it to the row's share. One line: icon, name, then the share ("68%", or "₹200 left" against
/// a budget) beside the amount.
struct SpendRow<Icon: View>: View {
    let title: String
    var subtitle: String? = nil
    let amount: Int64
    let fraction: Double
    let figure: String
    let color: Color
    var alert = false
    var chevron = false
    @ViewBuilder var icon: Icon

    var body: some View {
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if let line = amount > 0 ? subtitle : (subtitle ?? "Nothing spent") {
                    Text(line).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if amount > 0 {
                Text(figure)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(alert ? Theme.error : Theme.muted)
            }
            Text(Money.format(amount))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(amount > 0 ? Theme.foreground : Theme.label2)

            if chevron {
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Theme.label2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(alignment: .leading) {
            GeometryReader { geo in
                Rectangle()
                    .fill((alert ? Theme.error : color).opacity(0.14))
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .background(Theme.surface)
        .clipShape(.rect(cornerRadius: 14))
        .contentShape(.rect)
        .animation(Theme.chart, value: fraction)
    }

    /// "68%"; under 1% shows "<1%" rather than a misleading 0%.
    static func percent(_ part: Int64, of whole: Int64) -> String {
        guard whole > 0, part > 0 else { return "0%" }
        let share = Double(part) / Double(whole)
        return share < 0.005 ? "<1%" : share.formatted(.percent.precision(.fractionLength(0)))
    }
}
