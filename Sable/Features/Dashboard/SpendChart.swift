import Charts
import SwiftUI

/// Spending as bars: one per day for a single month, one per month for a range. Every slot is drawn, so the
/// whole period is visible; days still to come are empty slots. A dashed line marks the average so far, and
/// the bars that rise above it are the days worth a look.
/// Tap a bar to inspect it (tap again to clear), or touch and hold to scrub. Scrubbing uses a UIKit long press,
/// since SwiftUI drag gestures (and chartXSelection) block the scroll view on iOS 26; the page turns scrolling
/// off while `scrubbing` is true.
struct SpendChart: View {
    let buckets: [SpendBucket]
    let byMonth: Bool
    let average: Int64
    /// Income per bar once unlocked; nil while it's hidden.
    var income: [Int: Int64]? = nil
    var hasIncome = false
    var toggleIncome: () -> Void = {}
    @Binding var selected: Int?
    @Binding var scrubbing: Bool

    private var top: Double {
        let peak = Double(max(buckets.map(\.amount).max() ?? 0, average, income?.values.max() ?? 0)) / 100
        return max(1, peak) * 1.18
    }

    var body: some View {
        // Charts traps on an empty categorical domain (the first frame, before data loads).
        VStack(alignment: .leading, spacing: 10) {
            if buckets.isEmpty { Color.clear.frame(height: 180) } else { chart }
            legend
        }
    }

    /// The dashed line's key, kept out of the plot so it never sits on a bar.
    private var legend: some View {
        HStack(spacing: 12) {
            if income != nil {
                key(Theme.primary, "Spent")
                key(Theme.success, "Income")
                key(Theme.success.opacity(0.35), "Saved")
                if buckets.contains(where: { !$0.upcoming && $0.amount > (income?[$0.id] ?? .max) }) { key(Theme.error, "Over") }
            } else {
                HStack(spacing: 6) {
                    Rectangle()
                        .fill(.clear)
                        .frame(width: 14, height: 1)
                        .overlay(Line().stroke(Theme.label2, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    Text(average > 0 ? "Average \(Money.format(average)) a \(byMonth ? "month" : "day")" : "No spending yet")
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 4)
            if byMonth {
                Button(action: toggleIncome) {
                    Label(
                        income != nil ? "Hide income" : hasIncome ? "Show income" : "Add income",
                        systemImage: income != nil ? "eye.slash" : hasIncome ? "eye" : "plus")
                }
                .buttonStyle(.press)
                .foregroundStyle(Theme.muted)
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.label2)
        .lineLimit(1)
    }

    private func key(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(text)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(buckets) { bucket in
                let x = String(bucket.id)
                let earned = bucket.upcoming ? nil : income?[bucket.id]
                // Categorical x: each slot is a band, so the bar width is a share of its slot.
                BarMark(
                    x: .value("When", x), yStart: .value("Spent", 0),
                    yEnd: .value("Spent", earned.map { min(height(bucket), Double($0) / 100) } ?? height(bucket)),
                    width: .ratio(byMonth ? 0.55 : 0.7)
                )
                .cornerRadius(byMonth ? 5 : 2.5)
                .foregroundStyle(color(bucket))
                if let earned {
                    let spent = Double(max(0, bucket.amount)) / 100
                    let cap = Double(earned) / 100
                    // Under the income line: room left over, a faint mint. Over it: the overspend, in rose.
                    BarMark(
                        x: .value("When", x), yStart: .value("Spent", min(spent, cap)), yEnd: .value("Spent", max(spent, cap)),
                        width: .ratio(0.55)
                    )
                    .cornerRadius(5)
                    .foregroundStyle(
                        spent <= cap ? Theme.success.opacity(dim(bucket) ? 0.07 : 0.16) : Theme.error.opacity(dim(bucket) ? 0.35 : 0.9))
                }
            }
            if let income {
                ForEach(buckets.filter { income[$0.id] != nil }) { bucket in
                    LineMark(
                        x: .value("When", String(bucket.id)), y: .value("Income", Double(income[bucket.id] ?? 0) / 100),
                        series: .value("Line", "income")
                    )
                    .foregroundStyle(Theme.success)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("When", String(bucket.id)), y: .value("Income", Double(income[bucket.id] ?? 0) / 100))
                        .symbolSize(28)
                        .foregroundStyle(Theme.success)
                }
            }
            if average > 0, income == nil {
                RuleMark(y: .value("Average", Double(average) / 100))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    .foregroundStyle(Theme.label2.opacity(0.8))
            }
        }
        .chartXScale(domain: buckets.map { String($0.id) })
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: xTicks.map(String.init)) { value in
                AxisValueLabel(collisionResolution: .disabled) {
                    if let id = value.as(String.self).flatMap(Int.init), let bucket = buckets.first(where: { $0.id == id }) {
                        Text(label(bucket)).font(.caption2).foregroundStyle(Theme.label2)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.border)
                AxisValueLabel {
                    if let rupees = value.as(Double.self), rupees > 0 {
                        Text(Self.compact(rupees)).font(.caption2).foregroundStyle(Theme.label2)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(.clear)
                    .contentShape(.rect)
                    .onTapGesture { location in tap(at: location, proxy: proxy, geometry: geometry) }
                    .gesture(HoldToScrub { location in scrub(to: location, proxy: proxy, geometry: geometry) })
            }
        }
        .frame(height: 180)
        .animation(Theme.chart, value: buckets)
        .animation(Theme.quick, value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(byMonth ? "Spending by month" : "Spending by day")
        .accessibilityValue("Average \(Money.format(average))")
    }

    /// Empty and upcoming slots keep a sliver of height so the whole period reads as a row of slots.
    private func height(_ bucket: SpendBucket) -> Double {
        max(Double(bucket.amount) / 100, top * 0.018)
    }

    private func color(_ bucket: SpendBucket) -> Color {
        if bucket.upcoming { return Theme.fill }
        if bucket.amount <= 0 { return Color.white.opacity(0.09) }
        guard let selected else { return Theme.primary }
        return bucket.id == selected ? Theme.foreground : Theme.primary.opacity(0.35)
    }

    private func dim(_ bucket: SpendBucket) -> Bool { selected != nil && selected != bucket.id }

    private var xTicks: [Int] {
        if byMonth { return buckets.count <= 6 ? buckets.map(\.id) : buckets.map(\.id).filter { ($0 - 1) % 2 == 0 } }
        return [1, 8, 15, 22, 29].filter { $0 <= buckets.count }
    }

    private func label(_ bucket: SpendBucket) -> String {
        if byMonth { return bucket.date.formatted(.dateTime.month(.abbreviated)) }
        return bucket.id == 1 ? bucket.date.formatted(.dateTime.day().month(.abbreviated)) : "\(bucket.id)"
    }

    private func bucket(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> SpendBucket? {
        guard let plot = proxy.plotFrame, let key: String = proxy.value(atX: location.x - geometry[plot].origin.x),
            let id = Int(key)
        else { return nil }
        return buckets.first { $0.id == id && !$0.upcoming }
    }

    private func tap(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        let hit = bucket(at: location, proxy: proxy, geometry: geometry)?.id
        selected = hit == selected ? nil : hit
    }

    private func scrub(to location: CGPoint?, proxy: ChartProxy, geometry: GeometryProxy) {
        guard let location else {
            scrubbing = false
            return
        }
        scrubbing = true
        if let id = bucket(at: location, proxy: proxy, geometry: geometry)?.id, id != selected { selected = id }
    }

    /// ₹850, ₹2.4k, ₹1.2L: Indian short forms.
    static func compact(_ rupees: Double) -> String {
        if rupees >= 100_000 { return "₹" + (rupees / 100_000).formatted(.number.precision(.fractionLength(0...1))) + "L" }
        if rupees >= 1_000 { return "₹" + (rupees / 1_000).formatted(.number.precision(.fractionLength(0...1))) + "k" }
        return "₹" + rupees.formatted(.number.precision(.fractionLength(0)))
    }
}

nonisolated private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path {
            $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}
