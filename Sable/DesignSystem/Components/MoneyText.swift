import SwiftUI

/// A large rupee amount: the ₹ sign and paise are smaller and muted so the rupees read first.
/// Counts to its new value when it changes.
/// Your pay stays behind the phone's passcode: blurred until the private details are unlocked (Store.unlockPrivate).
struct PayAmount<Content: View>: View {
    @Environment(Store.self) private var store
    @ViewBuilder var content: Content

    var body: some View {
        content.blur(radius: store.privateUnlocked ? 0 : 6).privacySensitive()
            .accessibilityLabel(store.privateUnlocked ? "" : "Hidden amount")
    }
}

struct AmountText: View {
    let paise: Int64
    var size: CGFloat = 40
    var sign: String? = nil
    var color = Theme.foreground

    var body: some View {
        let parts = Money.parts(paise)
        HStack(alignment: .firstTextBaseline, spacing: size * 0.03) {
            Text((sign ?? (paise < 0 ? "−" : "")) + "₹")
                .font(.system(size: size * 0.58, weight: .medium))
                .foregroundStyle(color.opacity(0.55))
            Text(parts.rupees)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(color)
                .contentTransition(.numericText(value: Double(paise)))
            if let fraction = parts.paise {
                Text("." + fraction)
                    .font(.system(size: size * 0.58, weight: .medium))
                    .foregroundStyle(color.opacity(0.55))
            }
        }
        .monospacedDigit()
        .tracking(-size * 0.022)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .animation(Theme.drawer, value: paise)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Money.format(paise))
    }
}

/// Up to three figures side by side in one panel, separated by hairlines. Replaces rows of boxed cards.
struct SummaryStrip: View {
    struct Item: Identifiable {
        let label: String
        let paise: Int64
        var sign: String? = nil
        var color = Theme.foreground
        var id: String { label }
    }

    let items: [Item]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Rectangle().fill(Theme.border).frame(width: 1).padding(.vertical, 12) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.label).font(.footnote).foregroundStyle(Theme.muted)
                    AmountText(paise: abs(item.paise), size: 20, sign: item.sign, color: item.color)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
        .panel()
    }
}

/// Calendar-style date block for anything due: day number over the month.
struct DateTile: View {
    let date: Date
    var tint = Theme.foreground

    var body: some View {
        VStack(spacing: -1) {
            Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                .font(.system(size: 9, weight: .bold))
                .tracking(0.4)
                .foregroundStyle(tint == Theme.foreground ? Theme.error : tint)
            Text(date.formatted(.dateTime.day()))
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .frame(width: 40, height: 40)
        .background(Color.white.opacity(0.07), in: .rect(cornerRadius: 11))
    }
}

/// Section title with an optional trailing action ("See all").
struct SectionHeader: View {
    let title: String
    var action: (title: String, run: () -> Void)?

    var body: some View {
        HStack {
            SectionLabel(title)
            Spacer()
            if let action {
                Button(action: action.run) {
                    HStack(spacing: 3) {
                        Text(action.title)
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.muted)
                }
                .buttonStyle(.press)
            }
        }
    }
}

extension View {
    /// Fades and lifts a section into place when the screen first opens, one after another.
    func reveal(_ order: Int, shown: Bool) -> some View {
        opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .animation(Theme.drawer.delay(Double(order) * 0.05), value: shown)
    }
}
