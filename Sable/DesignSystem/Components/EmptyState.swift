import SwiftUI

/// What a screen is for and the one thing to do next, instead of a page of zeros.
struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var action: (title: String, run: () -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            IconTile(symbol: symbol, color: Theme.foreground, size: 40)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(message).font(.subheadline).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            if let action { PrimaryButton(title: action.title, action: action.run) }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}

/// One row that opens a menu of categories. For screens where category is a setting, not the main task.
struct CategoryMenuRow: View {
    let selection: Int64?
    let onPick: (Int64?) -> Void
    @Environment(Store.self) private var store

    var body: some View {
        let current = store.category(selection)
        Menu {
            Button("None", systemImage: "circle.dashed") { onPick(nil) }
            ForEach(store.children(of: nil)) { item($0) }
        } label: {
            HStack(spacing: 12) {
                Avatar(name: "?", category: current, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Category").font(.caption).foregroundStyle(Theme.label2)
                    Text(selection == nil ? "Uncategorised" : store.path(of: selection)).font(.subheadline).foregroundStyle(
                        Theme.foreground
                    )
                    .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Theme.label2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .panel()
        }
    }

    /// A category with subcategories becomes a submenu, with the parent itself as its first choice.
    private func item(_ category: CategoryRow) -> AnyView {
        let children = store.children(of: category.id)
        if children.isEmpty {
            return AnyView(Button(category.name, systemImage: category.icon) { onPick(category.id) })
        }
        return AnyView(
            Menu {
                Button("All of \(category.name)", systemImage: category.icon) { onPick(category.id) }
                ForEach(children) { item($0) }
            } label: {
                Label(category.name, systemImage: category.icon)
            })
    }
}
