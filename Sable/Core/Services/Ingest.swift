import Foundation

/// Stores a message, parses it and records the result. Used by the Shortcuts action, the composer and imports.
enum Ingest {
    struct Outcome {
        let recorded: Bool
        let message: String
    }

    @discardableResult
    static func ingest(_ text: String, source: String, sender: String? = nil, at: Date = .now) -> Outcome {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return Outcome(recorded: false, message: "Empty message") }
        switch Database.shared.insertRaw(body, source: source, sender: sender, at: at) {
        case .duplicate(let id, let age):
            // Within two minutes it's one SMS caught by two automations ("Rs" and "debited"), or one file read
            // twice. Later, it's a resend or an identical second payment: Review lets you decide.
            if age > 120 { Database.shared.markSeenAgain(id) }
            return Outcome(recorded: false, message: "Already logged")
        case .new(let id):
            return process(rawId: id, body: body, sender: sender, receivedAt: at, matchContacts: source != "import")
        }
    }

    /// Bulk import (a .txt of SMS, one blank line between messages, optional `#sms` headers; see ImportFile) in
    /// one transaction, so 10,000 messages take seconds.
    static func importText(_ text: String) -> (recorded: Int, total: Int) {
        let messages = ImportFile.messages(text)
        let recorded = importMessages(messages)
        ContactNames.matchAll()
        return (recorded, messages.count)
    }

    /// One transaction for the batch; returns how many became payments.
    static func importMessages(_ messages: [ImportFile.Message]) -> Int {
        Database.shared.transaction {
            messages.filter { ingest($0.body, source: "import", sender: $0.sender, at: $0.at ?? .now).recorded }.count
        }
    }

    /// "Read again" in Review: re-runs the parser, skipping the sender check you've now overruled.
    static func reprocess(_ raw: RawRow) -> Outcome {
        process(rawId: raw.id, body: raw.body, sender: raw.sender, receivedAt: raw.at, matchContacts: true)
    }

    /// After an update: re-reads messages an older parser couldn't read. Cheap when there are none.
    static func reparseOutdated() {
        let stale = Database.shared.outdatedReview()
        guard !stale.isEmpty else { return }
        Database.shared.transaction { for raw in stale { _ = reprocess(raw) } }
    }

    /// Re-reads every message waiting in Review, e.g. after a parser rule was fixed.
    static func reparsePending() -> Int {
        Database.shared.transaction {
            Database.shared.rawMessages(status: "review").filter { reprocess($0).recorded }.count
        }
    }

    private static func process(rawId: Int64, body: String, sender: String?, receivedAt: Date, matchContacts: Bool) -> Outcome {
        let db = Database.shared
        switch SMSParser.parse(body, sender: sender, receivedAt: receivedAt) {
        case .ignored(let reason):
            db.setRawStatus(rawId, "ignored", note: reason)
            return Outcome(recorded: false, message: "Skipped: \(reason)")

        case .unrecognized(let reason):
            db.setRawStatus(rawId, "review", note: reason)
            return Outcome(recorded: false, message: "Needs review: \(reason)")

        case .balance(let b):
            let account = db.accountId(bank: b.bank ?? "Unknown", last4: b.last4, isCard: false)
            db.updateBalance(account: account, balance: b.balance, at: b.at)
            db.setRawStatus(rawId, "parsed", note: "Balance update")
            return Outcome(recorded: true, message: "Balance \(Money.format(b.balance))")

        case .mandate(let e):
            // AutoPay notices only link to an account you already have; they never create one.
            let account = e.last4.flatMap(db.existingAccount(last4:)) ?? db.singleBankAccount(bank: e.bank)
            db.applyMandate(e, account: account)
            db.setRawStatus(rawId, "parsed", note: "AutoPay \(e.kind.rawValue)")
            return Outcome(recorded: true, message: "AutoPay \(e.kind.rawValue): \(e.name)")

        case .txn(let p):
            guard let account = db.resolveAccount(bank: p.bank, last4: p.last4, isCard: p.isCard, creditCard: p.creditCard) else {
                db.setRawStatus(rawId, "review", note: "No account number")
                return Outcome(recorded: false, message: "Needs review: no account number")
            }
            let key = SMSParser.payeeKey(vpa: p.vpa, name: p.name)
            let known = Merchants.category(name: p.name, vpa: p.vpa, channel: p.channel, isCredit: p.isCredit)
            if let key, let known { db.seedPayeeCategory(key, known) }
            switch db.insertTxn(account: account, raw: rawId, p, categoryId: key == nil ? known : nil) {
            case .duplicate(let reason):
                // An SMS that joined a statement line as its text was read fine (and its balance counts); only
                // true repeats are skipped.
                let joined = reason.hasPrefix("Same payment as a statement")
                if joined, let balance = p.balance { db.updateBalance(account: account, balance: balance, at: p.date) }
                db.setRawStatus(rawId, joined ? "parsed" : "ignored", note: reason)
                return Outcome(recorded: false, message: "Duplicate")
            case .inserted(let id):
                if let balance = p.balance { db.updateBalance(account: account, balance: balance, at: p.date) }
                if let mandate = p.mandateKey {
                    db.applyMandateDebit(
                        txn: id, key: mandate, name: p.name ?? p.vpa ?? "AutoPay", amount: p.amount, account: account, at: p.date)
                }
                db.setRawStatus(rawId, "parsed", note: nil)
                // A friend paying back their part of a split (or you paying yours) settles it with no extra step.
                let share =
                    p.kind == .normal
                    ? db.matchShare(txn: id, isCredit: p.isCredit, amount: p.amount, vpa: p.vpa, name: p.name, at: p.date) : nil
                if matchContacts, p.vpa != nil { ContactNames.matchAll() }
                let who = share?.name ?? key.flatMap(db.payeeName) ?? p.name ?? p.vpa ?? p.channel
                let settled = share.map { $0.theyOwe ? " · \($0.name)'s share paid" : " · your share settled" } ?? ""
                return Outcome(recorded: true, message: "\(Money.format(p.amount)) \(p.isCredit ? "from" : "to") \(who)\(settled)")
            }
        }
    }
}
