import SwiftUI

/// One person in a split: their share and status, with the next action (request, pay, or mark paid).
struct ShareLine: View {
    let share: ShareRow
    let split: SplitRow
    @Environment(Store.self) private var store
    @AppStorage("upiID") private var myID = ""

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: share.name, key: share.vpa ?? share.phone)
            VStack(alignment: .leading, spacing: 2) {
                Text(share.name.displayName).font(.body.weight(.semibold)).lineLimit(1)
                Text(status).font(.subheadline).foregroundStyle(share.isSettled ? Theme.success : Theme.label2)
            }
            Spacer(minLength: 8)
            Text(Money.format(share.amount)).font(.body.weight(.semibold)).monospacedDigit()
                .foregroundStyle(share.isSettled ? Theme.muted : Theme.foreground)
            actions
        }
        .cell()
    }

    private var status: String {
        if let date = share.settledAt { return "Paid \(date.formatted(.dateTime.day().month(.abbreviated)))" }
        return share.theyOwe ? "Owes you" : "You owe"
    }

    private var actions: some View {
        Menu {
            if share.isSettled {
                Button("Mark as not paid", systemImage: "arrow.uturn.backward") { update { Database.shared.unsettleShare(share.id) } }
            } else {
                if share.theyOwe {
                    if let request {
                        ShareLink(
                            item: request.image, message: Text(request.message), preview: SharePreview(request.title, image: request.image)
                        ) {
                            Label("Send request", systemImage: "paperplane")
                        }
                    }
                } else if let vpa = share.vpa {
                    ForEach(UPILink.App.allCases) { app in
                        Button("Pay with \(app.rawValue)", systemImage: "indianrupeesign") {
                            Task {
                                let opened = await UPILink.pay(app, to: vpa, name: share.name, amount: share.amount, note: split.title)
                                if !opened { store.show("\(app.rawValue) isn't installed") }
                            }
                        }
                    }
                }
                Button("Mark as paid in cash", systemImage: "banknote") { update { Database.shared.settleShare(share.id, txn: nil) } }
            }
        } label: {
            Image(systemName: share.isSettled ? "checkmark.circle.fill" : "ellipsis.circle")
                .font(.system(size: 20))
                .foregroundStyle(share.isSettled ? Theme.success : Theme.muted)
                .frame(width: 34, height: 34)
        }
        .accessibilityLabel(share.isSettled ? "Paid" : "Actions for \(share.name)")
    }

    /// QR + message for this person's exact share. Needs your UPI ID, set once in Settings or the split.
    private var request: (image: Image, message: String, title: String)? {
        guard UPILink.isValid(myID),
            let url = UPILink.payURL(to: myID, name: UPILink.myName, amount: share.amount, note: split.title),
            let qr = UPILink.qrCode(for: url)
        else { return nil }
        let image = Image(uiImage: qr)
        return (
            image, UPILink.requestMessage(to: share.name, amount: share.amount, title: split.title, url: url),
            "\(Money.format(share.amount)) for \(split.title)"
        )
    }

    private func update(_ change: () -> Void) {
        change()
        store.reload()
    }
}

/// Your UPI ID, needed to send requests. Stored only on this phone.
struct UPIIDField: View {
    @AppStorage("upiID") private var myID = ""
    @AppStorage("upiName") private var myName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Your UPI ID, so friends can pay you")
            TextField("", text: $myID, prompt: Text("yourname@okaxis").foregroundStyle(Theme.muted))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .field()
            TextField("", text: $myName, prompt: Text("Your name, shown to them").foregroundStyle(Theme.muted)).field()
            if !myID.isEmpty && !UPILink.isValid(myID) {
                Text("That doesn't look like a UPI ID. It's the part with @, e.g. 98xxxxxxxx@ybl.").font(.subheadline).foregroundStyle(
                    Theme.warning)
            }
        }
    }
}
