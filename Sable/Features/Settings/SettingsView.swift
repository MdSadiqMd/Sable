import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(AppLock.self) private var lock
    @State private var contactsAllowed = ContactNames.allowed
    @State private var importKind = ImportKind.backup
    @State private var importing = false
    @State private var pendingRestore: URL?
    @State private var pendingSeed: SeedImport.File?

    enum ImportKind { case backup, sms, seed }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Settings")
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    smsCapture
                    privacy
                    SettingsSection(
                        "Splits",
                        footer:
                            "Used only in the split requests you send."
                    ) {
                        UPIIDField().padding(14)
                    }
                    data
                    hiddenAccounts
                    SettingsSection("Organise") {
                        SettingsRow(symbol: "circle.hexagongrid", title: "Categories and budgets") { store.go(.categories) }
                        Divider().overlay(Theme.border)
                        SettingsRow(symbol: "calendar", title: "Monthly payments and reminders") { store.go(.plans) }
                    }
                    tips
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        // The kind lives in its own state: SwiftUI clears `importing` before this completion runs.
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: importKind == .sms ? [.plainText, .text] : importKind == .seed ? [.json] : [.data, .item]
        ) { result in
            guard case .success(let url) = result else { return }
            switch importKind {
            case .sms: importSMS(url)
            case .backup: pendingRestore = url
            case .seed: readSeed(url)
            }
        }
        .confirmationDialog(
            "Import \(pendingSeed?.transactions.count ?? 0) payments?",
            isPresented: Binding(get: { pendingSeed != nil }, set: { if !$0 { pendingSeed = nil } }),
            titleVisibility: .visible
        ) {
            Button("Add to what's here") { importSeed(replace: false) }
            Button("Replace payments and accounts", role: .destructive) { importSeed(replace: true) }
        } message: {
            Text(
                "Payments already in Sable are skipped. Replacing clears payments, accounts and their labels first; categories, monthly payments and income stay. Your current data is saved first as before-import.sqlite."
            )
        }
        .confirmationDialog(
            "Replace all data with this backup?",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            titleVisibility: .visible
        ) {
            Button("Restore", role: .destructive) { if let url = pendingRestore { restore(url) } }
        } message: {
            Text("Your current data is saved first as before-restore.sqlite.")
        }
    }

    // MARK: Sections

    private var smsCapture: some View {
        SettingsSection(
            "Automatic SMS capture", footer: "Only new SMS are captured. Paste older ones with the + button, or import a text file below."
        ) {
            SettingsStep(1, "Open Shortcuts → Automation → + → Message.")
            SettingsStep(2, "Sender: Any Sender. Message Contains: Rs")
            SettingsStep(
                3, "iOS 26: choose Run Immediately. iOS 27: turn off Confirm Before Run, then Info → Privacy → Allow Running When Locked.")
            SettingsStep(
                4,
                "Add the action \"Log Bank SMS\". Set Message to the automation's Message → Content, and Sender to Message → Sender. Turn off Show When Run."
            )
            SettingsStep(5, "Repeat for INR, debited and credited. A message caught twice is stored once.")
        }
    }

    private var privacy: some View {
        SettingsSection("Privacy") {
            ToggleRow(
                title: "Lock with Face ID", detail: "Asks when you open Sable. Your passcode works too.",
                isOn: Binding(get: { lock.enabled }, set: { on in Task { await lock.setEnabled(on) } }))
            Divider().overlay(Theme.border)
            SettingsRow(symbol: "person.crop.circle", title: contactsAllowed ? "Find contacts in payments" : "Allow Contacts") {
                if contactsAllowed {
                    report(ContactNames.matchAll())
                    Classify.runOnce()
                    ContactPhotos.shared.load(force: true)
                } else {
                    Task {
                        contactsAllowed = await ContactNames.requestAccess()
                        if contactsAllowed {
                            report(ContactNames.matchAll())
                            Classify.runOnce()
                            ContactPhotos.shared.load(force: true)
                        }
                    }
                }
            }
        }
    }

    private var data: some View {
        SettingsSection(
            "Your data",
            footer:
                "Everything stays on this phone. Restoring saves your current data first."
        ) {
            ShareLink(item: DatabaseBackup(), preview: SharePreview("Sable backup")) {
                SettingsRowLabel(symbol: "square.and.arrow.up", title: "Back up")
            }
            Divider().overlay(Theme.border)
            SettingsRow(symbol: "arrow.counterclockwise", title: "Restore from backup") {
                importKind = .backup
                importing = true
            }
            Divider().overlay(Theme.border)
            ShareLink(item: TransactionsCSV(), preview: SharePreview("Sable transactions")) {
                SettingsRowLabel(symbol: "tablecells", title: "Export CSV for spreadsheets")
            }
            Divider().overlay(Theme.border)
            ShareLink(item: ParserLog(), preview: SharePreview("Sable parser log")) {
                SettingsRowLabel(symbol: "doc.text.magnifyingglass", title: "Export parser log (unread SMS)")
            }
            Divider().overlay(Theme.border)
            SettingsRow(symbol: "text.badge.plus", title: "Import SMS from a text file") {
                importKind = .sms
                importing = true
            }
            Divider().overlay(Theme.border)
            SettingsRow(symbol: "square.and.arrow.down", title: "Import a seed file (PhonePe, Google Pay)") {
                importKind = .seed
                importing = true
            }
        }
    }

    /// Accounts marked "not mine", with a way back.
    @ViewBuilder
    private var hiddenAccounts: some View {
        let hidden = Database.shared.hiddenAccounts()
        if !hidden.isEmpty {
            SettingsSection("Hidden accounts") {
                ForEach(hidden) { account in
                    SettingsRow(symbol: "eye", title: "Show \(account.title) again") {
                        Database.shared.setAccountHidden(account.id, false)
                        store.reload()
                    }
                    if account.id != hidden.last?.id { Divider().overlay(Theme.border) }
                }
            }
        }
    }

    private var tips: some View {
        SettingsSection("So nothing is missed") {
            SettingsTip(
                "bolt.slash", "Turn off UPI Lite in PhonePe and Google Pay. Those payments get no SMS and don't appear on bank statements.")
            SettingsTip(
                "envelope",
                "Keep your email registered with every bank. From January 2027 banks may skip SMS for ₹500 and below, but email alerts stay mandatory."
            )
            SettingsTip(
                "creditcard",
                "A debit card can show up as its own account. Touch and hold it under Accounts on the Overview and merge it into its bank account."
            )
        }
    }

    // MARK: Actions

    private func importSMS(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            store.show("Couldn't read that file")
            return
        }
        let result = Ingest.importText(text)
        store.reload()
        store.show("Recorded \(result.recorded) of \(result.total) messages")
    }

    private func readSeed(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            pendingSeed = try SeedImport.read(url)
        } catch {
            store.show("That isn't a Sable seed file")
        }
    }

    private func importSeed(replace: Bool) {
        guard let file = pendingSeed else { return }
        pendingSeed = nil
        do {
            let outcome = try SeedImport.run(file, replace: replace)
            store.reload()
            Reminders.sync()
            store.show("Added \(outcome.added) payments, skipped \(outcome.skipped); \(outcome.review) to review")
        } catch {
            store.show("Nothing imported: \(error.localizedDescription)")
        }
    }

    private func restore(_ url: URL) {
        pendingRestore = nil
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            try Database.shared.restore(from: url)
            store.reload()
            Reminders.sync()
            store.show("Restored")
        } catch {
            store.show(error.localizedDescription)
        }
    }

    private func report(_ named: Int) {
        store.reload()
        store.show(named == 0 ? "No new matches" : named == 1 ? "1 contact found" : "\(named) contacts found")
    }
}
