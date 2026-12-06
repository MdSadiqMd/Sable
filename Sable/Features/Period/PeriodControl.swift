import SwiftUI

/// "‹ November ›" in a page header. The arrows step a whole period back or forward; tapping the title opens
/// the month picker for a different month or a range.
struct PeriodControl: View {
    @Environment(Store.self) private var store
    @State private var picking = false

    var body: some View {
        let period = store.period
        HStack(spacing: 0) {
            Button {
                step(-1)
            } label: {
                Image(systemName: "chevron.left").frame(width: 30, height: 32)
            }
            .accessibilityLabel("Previous")
            Button {
                picking = true
            } label: {
                Text(period.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 2)
            }
            .accessibilityHint("Choose a month or a range of months")
            Button {
                step(1)
            } label: {
                Image(systemName: "chevron.right").frame(width: 30, height: 32)
            }
            .disabled(!period.hasNext)
            .opacity(period.hasNext ? 1 : 0.25)
            .accessibilityLabel("Next")
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Theme.muted)
        .buttonStyle(.press)
        .panel(fill: Theme.fill, stroke: Theme.border, radius: 16)
        .sensoryFeedback(.selection, trigger: period)
        .sheet(isPresented: $picking) { PeriodPicker() }
    }

    private func step(_ by: Int) {
        withAnimation(Theme.quick) { store.period = store.period.shifted(by: by) }
    }
}
