import SwiftUI

/// Create or edit a category: name, where it sits (top level or inside another), icon, colour and budget.
struct CategorySheet: View {
    let category: CategoryRow?
    /// New subcategories start inside this one.
    var parent: Int64? = nil
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = "square.grid.2x2"
    @State private var color: UInt32 = 0xA3A3A3
    @State private var budget = ""
    @State private var confirmDelete = false
    @State private var parentId: Int64?

    private static let icons = [
        "fork.knife", "cup.and.saucer", "carrot", "cart", "bag", "tag", "car", "bus", "fuelpump", "airplane", "receipt", "house",
        "key", "simcard", "iphone", "bolt", "wifi", "tv", "play.square.stack", "popcorn", "gamecontroller", "music.note",
        "stethoscope", "pills", "dumbbell", "graduationcap", "book.closed", "figure.and.child.holdinghands", "heart", "pawprint",
        "gift", "tshirt", "scissors", "wrench.and.screwdriver", "chart.line.uptrend.xyaxis", "banknote", "briefcase",
        "creditcard", "square.grid.2x2",
    ]
    private static let colors: [UInt32] = [
        0xFB923C, 0xFBBF24, 0xA3E635, 0x34D399, 0x2DD4BF, 0x22D3EE, 0x38BDF8,
        0x818CF8, 0xA78BFA, 0xE879F9, 0xF472B6, 0xFB7185, 0x94A3B8, 0xA3A3A3,
    ]
    private let grid = Array(repeating: GridItem(.flexible(), spacing: 8), count: 7)

    private var invalid: Bool {
        name.trimmingCharacters(in: .whitespaces).isEmpty || (!budget.isEmpty && Money.paise(budget) == nil)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(category == nil ? (parent == nil ? "New category" : "New subcategory") : "Edit category").font(.headline)
                TextField("", text: $name, prompt: Text(parent == nil ? "Name" : "e.g. Mom's phone").foregroundStyle(Theme.muted)).field()
                placement
                iconGrid
                colorGrid
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Monthly budget (optional)")
                    TextField("", text: $budget, prompt: Text("₹0").foregroundStyle(Theme.muted)).keyboardType(.decimalPad).field()
                }
                PrimaryButton(title: "Save", disabled: invalid, action: save)
                if category != nil {
                    DestructiveButton(title: "Delete category") { confirmDelete = true }
                }
            }
            .padding(20)
        }
        .sheetStyle()
        .onAppear(perform: load)
        .confirmationDialog(
            "Delete \(category?.name ?? "")? Its payments become uncategorised.", isPresented: $confirmDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let id = category?.id { Database.shared.deleteCategory(id) }
                store.reload()
                store.path = []
                dismiss()
            }
        }
    }

    private var iconGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Icon")
            LazyVGrid(columns: grid, spacing: 8) {
                ForEach(Self.icons, id: \.self) { symbol in
                    let on = icon == symbol
                    Button {
                        icon = symbol
                    } label: {
                        Image(systemName: symbol)
                            .font(.system(size: 15))
                            .foregroundStyle(on ? Color(category: color) : Theme.muted)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .panel(
                                fill: on ? Color(category: color).opacity(0.14) : Theme.fill,
                                stroke: on ? Color(category: color).opacity(0.6) : Theme.border, radius: Theme.radius)
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    private var colorGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Colour")
            LazyVGrid(columns: grid, spacing: 8) {
                ForEach(Self.colors, id: \.self) { c in
                    Button {
                        color = c
                    } label: {
                        Circle()
                            .fill(Color(category: c))
                            .frame(width: 28, height: 28)
                            .overlay(Circle().strokeBorder(Theme.foreground, lineWidth: color == c ? 2 : 0))
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    /// Top level, or inside any category except this one and those nested under it (that would make a loop).
    private var placement: some View {
        let blocked = category.map { store.subtree(of: $0.id) } ?? []
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Inside")
            Menu {
                Button("Top level", systemImage: "square.stack") { parentId = nil }
                ForEach(store.categories.filter { !blocked.contains($0.id) }) { option in
                    Button(store.path(of: option.id), systemImage: option.icon) { parentId = option.id }
                }
            } label: {
                HStack {
                    Text(parentId == nil ? "Top level" : store.path(of: parentId)).font(.subheadline).foregroundStyle(Theme.foreground)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.label2)
                }
                .field()
            }
        }
    }

    private func load() {
        parentId = category?.parentId ?? parent
        if let parent = store.category(parent), category == nil {
            icon = parent.icon
            color = parent.color
        }
        guard let category else { return }
        name = category.name
        icon = category.icon
        color = category.color
        budget = category.budget.map(Money.decimal) ?? ""
    }

    private func save() {
        Database.shared.saveCategory(
            id: category?.id, name: name.trimmingCharacters(in: .whitespaces), icon: icon, color: color,
            budget: Money.paise(budget).flatMap { $0 > 0 ? $0 : nil }, parent: parentId)
        store.reload()
        dismiss()
    }
}
