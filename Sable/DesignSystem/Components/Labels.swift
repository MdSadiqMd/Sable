import SwiftUI

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.foreground)
    }
}

struct Badge: View {
    let text: String
    var color = Theme.muted

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.caption2.weight(.medium)).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
    }
}

/// Label on the left, value on the right, for detail panels.
struct InfoRow: View {
    let label: String
    let value: String
    var mono = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.label2)
            Spacer(minLength: 16)
            Text(value)
                .font(mono ? .system(.subheadline, design: .monospaced) : .subheadline)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
