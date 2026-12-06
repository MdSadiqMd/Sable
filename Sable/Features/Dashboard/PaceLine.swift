import Charts
import SwiftUI

/// A single month as one running-total line across the whole month: how your spending has built up so far.
/// Tap a day to inspect it (tap again to clear), or touch and hold to scrub. Same gesture rules as SpendChart.
struct PaceLine: View {
    struct Point: Identifiable, Hashable {
        let day: Int
        let total: Int64
        var id: Int { day }
    }

    let current: [Point]
    let days: Int
    let start: Date
    @Binding var selected: Int?
    @Binding var scrubbing: Bool

    private var top: Double { max(1, Double(current.last?.total ?? 0) / 100) * 1.15 }

    var body: some View { chart }

    private var chart: some View {
        Chart {
            ForEach(current) { point in
                LineMark(x: .value("Day", point.day), y: .value("Spent", Double(point.total) / 100), series: .value("Line", "current"))
                    .foregroundStyle(Theme.primary)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            if let point = selected.flatMap({ day in current.first { $0.day == day } }) ?? current.last {
                if selected != nil {
                    RuleMark(x: .value("Day", point.day)).foregroundStyle(Theme.input).lineStyle(StrokeStyle(lineWidth: 1))
                }
                PointMark(x: .value("Day", point.day), y: .value("Spent", Double(point.total) / 100))
                    .symbolSize(70)
                    .foregroundStyle(Theme.foreground)
            }
        }
        .chartXScale(domain: 1...max(2, days), range: .plotDimension(padding: 8))
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: [1, 8, 15, 22, 29].filter { $0 <= days }) { value in
                AxisValueLabel {
                    if let day = value.as(Int.self) {
                        Text(day == 1 ? start.formatted(.dateTime.day().month(.abbreviated)) : "\(day)")
                            .font(.caption2)
                            .foregroundStyle(Theme.label2)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Theme.border)
                AxisValueLabel {
                    if let rupees = value.as(Double.self), rupees > 0 {
                        Text(SpendChart.compact(rupees)).font(.caption2).foregroundStyle(Theme.label2)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(.clear)
                    .contentShape(.rect)
                    .onTapGesture { location in
                        let day = self.day(at: location, proxy: proxy, geometry: geometry)
                        selected = day == selected ? nil : day
                    }
                    .gesture(
                        HoldToScrub { location in
                            guard let location else {
                                scrubbing = false
                                return
                            }
                            scrubbing = true
                            if let day = day(at: location, proxy: proxy, geometry: geometry), day != selected { selected = day }
                        })
            }
        }
        .frame(height: 180)
        .animation(Theme.chart, value: current)
        .animation(Theme.quick, value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spending this month, day by day")
        .accessibilityValue(Money.format(current.last?.total ?? 0))
    }

    /// Days that have happened only; the future has nothing to inspect.
    private func day(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Int? {
        guard let plot = proxy.plotFrame, let x: Double = proxy.value(atX: location.x - geometry[plot].origin.x) else { return nil }
        return min(max(1, Int(x.rounded())), current.last?.day ?? 1)
    }
}
