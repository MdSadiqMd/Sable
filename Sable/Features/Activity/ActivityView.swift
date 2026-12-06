import SwiftUI

/// Every transaction grouped by day, with search and filters. Shows the latest 300 matches.
struct ActivityView: View {
    @Environment(Store.self) private var store
    @State private var filter = TxnFilter()
    @State private var days: [TxnDay] = []
    @State private var selected: TxnRow?

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: store.accountFilter?.title ?? "Activity") {
                if store.accountFilter != nil {
                    GhostButton(title: "All accounts") { store.go(.activity) }
                }
            }
            searchField.padding(.horizontal, 16)
            chips.padding(.vertical, 10)
            TxnList(days: days, selected: $selected)
        }
        .task(id: "\(filter.search)|\(filter.mode.rawValue)|\(store.version)|\(store.accountFilter?.id ?? 0)") {
            var f = filter
            f.account = store.accountFilter?.id
            days = TxnDay.group(Database.shared.txns(f))
        }
        .sheet(item: $selected) { TransactionSheet(txnId: $0.id) }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.footnote).foregroundStyle(Theme.muted)
            TextField("", text: $filter.search, prompt: Text("Search name, UPI ID, reference or note").foregroundStyle(Theme.muted))
                .font(.subheadline)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !filter.search.isEmpty {
                Button {
                    filter.search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
                }
                .buttonStyle(.press)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .panel(fill: Theme.fill, stroke: Theme.input, radius: Theme.radius)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(TxnFilter.Mode.allCases, id: \.self) { mode in
                    let on = filter.mode == mode
                    Button {
                        withAnimation(Theme.quick) { filter.mode = mode }
                    } label: {
                        Text(mode.rawValue)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(on ? Theme.foreground : Theme.muted)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .panel(fill: on ? Theme.selected : .clear, stroke: on ? Theme.input : Theme.border, radius: 15)
                    }
                    .buttonStyle(.press)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }
}
