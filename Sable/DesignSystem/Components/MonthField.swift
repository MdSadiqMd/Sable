import SwiftUI

/// A month as two compact menus ("November" "2026") that never wrap. `value` is yyyymm.
struct MonthField: View {
    let title: String
    @Binding var value: Int
    var years: ClosedRange<Int> = (Calendar.current.component(.year, from: .now) - 10)...(Calendar.current.component(.year, from: .now) + 1)

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.subheadline).lineLimit(1)
            Spacer(minLength: 8)
            Menu {
                Picker("Month", selection: Binding(get: { value % 100 }, set: { value = value / 100 * 100 + $0 })) {
                    ForEach(1...12, id: \.self) { Text(Calendar.current.monthSymbols[$0 - 1]).tag($0) }
                }
            } label: {
                chip(Calendar.current.monthSymbols[max(0, min(11, value % 100 - 1))])
            }
            Menu {
                Picker("Year", selection: Binding(get: { value / 100 }, set: { value = $0 * 100 + value % 100 })) {
                    ForEach(years.reversed(), id: \.self) { Text(String($0)).tag($0) }
                }
            } label: {
                chip(String(value / 100))
            }
        }
    }

    private func chip(_ text: String) -> some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1).fixedSize()
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.foreground)
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 8))
    }
}
