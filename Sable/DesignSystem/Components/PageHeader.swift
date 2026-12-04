import SwiftUI

/// The top bar of every screen: back (on pushed pages), title, optional actions.
struct PageHeader<Trailing: View>: View {
    let title: String
    var back = false
    @ViewBuilder var trailing: Trailing
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 6) {
            // Top-level pages start with their title; pushed pages get a back button.
            if back {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.press)
                .accessibilityLabel("Back")
            }
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.leading, back ? 6 : 16)
        .padding(.trailing, 16)
        .frame(height: 48)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, back: Bool = false) {
        self.init(title: title, back: back) { EmptyView() }
    }
}
