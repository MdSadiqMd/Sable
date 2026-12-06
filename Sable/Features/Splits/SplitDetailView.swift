import SwiftUI

/// One split: the bill, your share, and each person's status. Shares settle themselves when payment SMS arrive.
struct SplitDetailView: View {
    let id: Int64
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var split: SplitRow?
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: split?.title.displayName ?? "Split", back: true) {
                Menu {
                    Button("Delete split", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).frame(width: 32, height: 32)
                }
                .accessibilityLabel("More")
            }
            if let split {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(
                                "\(split.shares.first?.theyOwe == false ? "They paid" : "You paid") · \(split.createdAt.formatted(.dateTime.day().month(.abbreviated)))"
                            )
                            .font(.footnote)
                            .foregroundStyle(Theme.label2)
                            AmountText(paise: split.total, size: 40)
                            Text("\(split.shares.count - split.open.count) of \(split.shares.count) settled").font(.footnote)
                                .foregroundStyle(Theme.label2)
                            ProgressBar(
                                fraction: Double(split.shares.count - split.open.count) / Double(max(1, split.shares.count)),
                                color: split.open.isEmpty ? Theme.success : Theme.primary
                            )
                            .padding(.top, 6)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        SummaryStrip(items: summary(split))
                        VStack(spacing: 8) {
                            ForEach(split.shares) { ShareLine(share: $0, split: split) }
                        }
                        if split.shares.contains(where: \.theyOwe) && !UPILink.isValid(UPILink.myID) { UPIIDField() }
                        Text(
                            "Each share is marked paid on its own when the UPI payment SMS arrives. If a payment can't be matched to one person, Review asks who it was from."
                        )
                        .font(.footnote)
                        .foregroundStyle(Theme.label2)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
        .task(id: store.version) { split = Database.shared.split(id) }
        .confirmationDialog(
            "Delete this split? The bill counts fully as your spending again.", isPresented: $confirmDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Database.shared.deleteSplit(id)
                store.reload()
                dismiss()
            }
        }
    }

    private func summary(_ split: SplitRow) -> [SummaryStrip.Item] {
        if split.shares.first?.theyOwe == false {
            return [.init(label: "You owe", paise: split.youOwe, color: split.youOwe > 0 ? Theme.error : Theme.foreground)]
        }
        return [
            .init(label: "Your share", paise: split.yourShare),
            .init(label: "Still owed", paise: split.owedToYou, color: split.owedToYou > 0 ? Theme.success : Theme.foreground),
        ]
    }
}
