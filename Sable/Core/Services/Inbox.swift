import Foundation

/// Files put in the Sable folder of the Files app (or copied there from a Mac) are imported the next time the
/// app comes to the front: PhonePe CSV and Google Pay PDF statements, SMS text files, labels and seed files. Each file is removed once it's in. Thousands of SMS
/// go in slices between screen updates, so the app keeps responding.
enum Inbox {
    private static var running = false

    /// Returns whether an import was started.
    @discardableResult
    static func importDropped(_ store: Store) -> Bool {
        guard !running else { return true }
        let files = ((try? FileManager.default.contentsOfDirectory(at: .documentsDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["txt", "json", "csv", "pdf"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { return false }
        running = true
        Task {
            for url in files { await importFile(url, store: store) }
            Classify.runOnce()
            Classify.fileObvious()
            ContactPhotos.shared.load(force: true)
            store.reload()
            running = false
        }
        return true
    }

    private static func importFile(_ url: URL, store: Store) async {
        let name = url.lastPathComponent
        let kind = url.pathExtension.lowercased()
        if kind == "csv" || kind == "pdf" {
            if let outcome = kind == "csv" ? StatementImport.phonePe(url) : StatementImport.googlePay(url) {
                store.show("\(name): added \(outcome.added) payments, \(outcome.review) to review")
            } else {
                store.show("\(name) isn't a PhonePe or Google Pay statement")
                return
            }
        } else if kind == "json" {
            if let labels = PayeeLabels.read(url) {
                store.show("\(name): \(PayeeLabels.apply(labels)) payees filed")
            } else {
                do {
                    let outcome = try SeedImport.run(try SeedImport.read(url), replace: false)
                    store.show("\(name): added \(outcome.added) payments, \(outcome.review) to review")
                } catch {
                    store.show("\(name) isn't a Sable seed file")
                    return
                }
            }
        } else {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
            let messages = ImportFile.messages(text)
            var recorded = 0
            for start in stride(from: 0, to: messages.count, by: 300) {
                recorded += Ingest.importMessages(Array(messages[start..<min(start + 300, messages.count)]))
                store.show("Reading \(name)… \(min(start + 300, messages.count)) of \(messages.count)")
                await Task.yield()
            }
            ContactNames.matchAll()
            store.show("\(name): \(recorded) payments from \(messages.count) messages")
        }
        try? FileManager.default.removeItem(at: url)
        store.reload()
        Reminders.sync()
    }
}
