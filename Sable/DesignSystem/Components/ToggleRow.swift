import SwiftUI

/// Toggle row in T3 style, used inside panels.
struct ToggleRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline)
                if let detail { Text(detail).font(.caption).foregroundStyle(Theme.label2) }
            }
        }
        .tint(Theme.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
