import SwiftUI

/// Category chips that drill down: pick Bills and its subcategories appear below, pick Mobile recharge and its
/// own (Mine, Mom's) appear under that. Tapping the chosen chip again steps back up. `nil` means uncategorized.
struct CategoryPicker: View {
    @Binding var selection: Int64?
    /// Called only when you tap a chip, never when the selection is set in code.
    var onPick: ((Int64?) -> Void)?
    @Environment(Store.self) private var store

    var body: some View {
        let chain = store.ancestry(of: selection)
        VStack(alignment: .leading, spacing: 12) {
            row(store.children(of: nil), chosen: chain.first?.id)
            ForEach(chain) { node in
                let children = store.children(of: node.id)
                if !children.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Inside \(node.name)").font(.caption).foregroundStyle(Theme.label2)
                        row(children, chosen: chain.first { $0.parentId == node.id }?.id)
                    }
                    .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
        }
    }

    private func row(_ categories: [CategoryRow], chosen: Int64?) -> some View {
        FlowLayout {
            ForEach(categories) { category in
                chip(category, inPath: category.id == chosen)
            }
        }
    }

    private func chip(_ category: CategoryRow, inPath: Bool) -> some View {
        let exact = category.id == selection
        let color = Color(category: category.color)
        return Button {
            withAnimation(Theme.quick) {
                // Tap the selected chip to step back to its parent; tap an ancestor to collapse to it.
                selection = exact ? category.parentId : category.id
            }
            onPick?(selection)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: category.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
                Text(category.name).font(.footnote).lineLimit(1).fixedSize()
                if inPath && !store.children(of: category.id).isEmpty {
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.label2)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .panel(
                fill: exact ? color.opacity(0.18) : inPath ? color.opacity(0.08) : Theme.fill,
                stroke: exact ? color.opacity(0.7) : inPath ? color.opacity(0.35) : Theme.border, radius: Theme.radius)
        }
        .buttonStyle(.press)
    }
}
