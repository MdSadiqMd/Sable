import SwiftUI

/// Pick one month or a range: tap a month, then tap another to stretch it into a range (either order).
/// Presets cover the usual asks, including India's April–March financial year.
struct PeriodPicker: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var first: Date?
    @State private var second: Date?
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var spent: [Int: Int64] = [:]

    private let cal = Calendar.current
    private let grid = Array(repeating: GridItem(.flexible(), spacing: 0), count: 3)
    private var draft: Period? { first.map { Period(from: $0, to: second ?? $0) } }
    private var thisMonth: Date { Period.thisMonth.start }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Choose months").font(.headline)
            presets
            VStack(spacing: 12) {
                yearSwitcher
                LazyVGrid(columns: grid, spacing: 6) {
                    ForEach(1...12, id: \.self) { month in monthCell(month) }
                }
            }
            .padding(14)
            .panel()
            Text(hint).font(.footnote).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .center)
            PrimaryButton(title: draft.map { "Show \($0.title)" } ?? "Pick a month", disabled: draft == nil) {
                if let draft { withAnimation(Theme.quick) { store.period = draft } }
                dismiss()
            }
        }
        .padding(20)
        .sheetStyle([.height(620), .large])
        .task(id: year) {
            let fresh = Database.shared.monthlySpend(year: year)
            withAnimation(Theme.quick) { spent = fresh }
        }
        .onAppear {
            first = store.period.start
            second = store.period.isSingleMonth ? nil : store.period.lastMonth
            year = cal.component(.year, from: store.period.lastMonth)
        }
        .sensoryFeedback(.selection, trigger: draft)
    }

    private var hint: String {
        guard let draft else { return "Pick a month, or two for a range" }
        if draft.isSingleMonth { return "Pick another for a range" }
        return "\(draft.months) months selected"
    }

    private var presets: some View {
        let fyStartYear = cal.component(.month, from: .now) >= 4 ? cal.component(.year, from: .now) : cal.component(.year, from: .now) - 1
        let fyStart = cal.date(from: DateComponents(year: fyStartYear, month: 4, day: 1)) ?? thisMonth
        let janStart = cal.date(from: DateComponents(year: cal.component(.year, from: .now), month: 1, day: 1)) ?? thisMonth
        let items: [(String, Period)] = [
            ("This month", .thisMonth),
            ("Last month", Period.thisMonth.previous),
            ("Last 3 months", Period(start: cal.date(byAdding: .month, value: -2, to: thisMonth) ?? thisMonth, months: 3)),
            ("Last 6 months", Period(start: cal.date(byAdding: .month, value: -5, to: thisMonth) ?? thisMonth, months: 6)),
            ("This year", Period(from: janStart, to: thisMonth)),
            ("This financial year", Period(start: fyStart, months: 12)),
            ("All time", Period(from: Database.shared.firstPaymentDate() ?? thisMonth, to: thisMonth)),
        ]
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(items, id: \.0) { title, period in
                    let on = draft == period
                    Button {
                        first = period.start
                        second = period.isSingleMonth ? nil : period.lastMonth
                        year = cal.component(.year, from: period.lastMonth)
                    } label: {
                        Text(title)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(on ? Theme.foreground : Theme.muted)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .panel(fill: on ? Theme.selected : .clear, stroke: on ? Theme.input : Theme.border, radius: 16)
                    }
                    .buttonStyle(.press)
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -20)
    }

    private var yearSwitcher: some View {
        HStack {
            Button {
                year -= 1
            } label: {
                Image(systemName: "chevron.left").frame(width: 36, height: 32)
            }
            .accessibilityLabel("Previous year")
            Spacer()
            Text(String(year)).font(.subheadline.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
            Spacer()
            Button {
                year += 1
            } label: {
                Image(systemName: "chevron.right").frame(width: 36, height: 32)
            }
            .disabled(year >= cal.component(.year, from: .now))
            .opacity(year >= cal.component(.year, from: .now) ? 0.25 : 1)
            .accessibilityLabel("Next year")
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.muted)
        .buttonStyle(.press)
        .animation(Theme.quick, value: year)
    }

    /// A range draws as one continuous band: ends are rounded, months in between are square.
    private func monthCell(_ month: Int) -> some View {
        let date = cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? thisMonth
        let future = date > thisMonth
        let range = draft
        let inside = range.map { date >= $0.start && date < $0.end } ?? false
        let isStart = range?.start == date
        let isEnd = range?.lastMonth == date
        return Button {
            pick(date)
        } label: {
            VStack(spacing: 3) {
                Text(date.formatted(.dateTime.month(.abbreviated)))
                    .font(.subheadline.weight(isStart || isEnd ? .semibold : .medium))
                Text(future ? " " : (spent[month] ?? 0) > 0 ? SpendChart.compact(Double(spent[month] ?? 0) / 100) : "–")
                    .font(.caption2)
                    .monospacedDigit()
                    .opacity(0.75)
                Capsule()
                    .fill(isStart || isEnd ? Theme.onPrimary.opacity(0.6) : Theme.primary)
                    .frame(width: 28 * monthShare(month), height: 2)
                    .frame(width: 28, alignment: .leading)
                    .opacity(future ? 0 : 1)
            }
            .foregroundStyle(future ? Theme.label2.opacity(0.5) : isStart || isEnd ? Theme.onPrimary : Theme.foreground)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background {
                if inside {
                    UnevenRoundedRectangle(
                        topLeadingRadius: isStart || month % 3 == 1 ? 12 : 0, bottomLeadingRadius: isStart || month % 3 == 1 ? 12 : 0,
                        bottomTrailingRadius: isEnd || month % 3 == 0 ? 12 : 0, topTrailingRadius: isEnd || month % 3 == 0 ? 12 : 0
                    )
                    .fill(Theme.primary.opacity(0.22))
                }
            }
            .background {
                if isStart || isEnd { RoundedRectangle(cornerRadius: 12).fill(Theme.primary) }
            }
            .overlay {
                if date == thisMonth && !(isStart || isEnd) {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.input, lineWidth: 1)
                }
            }
        }
        .buttonStyle(.press)
        .disabled(future)
        .accessibilityLabel(date.formatted(.dateTime.month(.wide).year()))
        .accessibilityAddTraits(inside ? .isSelected : [])
    }

    /// A month's spending against the year's biggest month, for the hairline under each cell.
    private func monthShare(_ month: Int) -> CGFloat {
        let peak = spent.values.max() ?? 0
        return peak > 0 ? CGFloat(spent[month] ?? 0) / CGFloat(peak) : 0
    }

    /// First tap picks a month; a second tap stretches it into a range; a third starts over.
    private func pick(_ date: Date) {
        withAnimation(Theme.quick) {
            if let start = first, second == nil, start != date {
                second = date
            } else {
                first = date
                second = nil
            }
        }
    }
}
