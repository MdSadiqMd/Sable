import Foundation

/// Imports a seed file made by Seed/build_seed.py from your PhonePe and Google Pay statements.
/// Payments go in through the same path as bank SMS (same payee keys, same duplicate checks), so importing a
/// file twice, or a statement that overlaps SMS you already have, adds nothing twice. Payee labels from the
/// file never replace one you chose yourself.
enum SeedImport {
    struct File: Decodable {
        struct Account: Decodable {
            let bank: String
            let last4: String
            let disabled: Bool
        }
        struct NewCategory: Decodable {
            let path: String
            let icon: String
            let color: UInt32
        }
        struct Payee: Decodable {
            let name: String
            let category: String
        }
        struct Txn: Decodable {
            let date: String
            let amount: Int64
            let credit: Bool
            let name: String
            let ref: String
            let account: String
            let kind: String
            let review: Bool
        }
        let version: Int
        let accounts: [Account]
        let categories: [NewCategory]
        let payees: [Payee]
        let transactions: [Txn]
    }

    struct Outcome {
        var added = 0
        var skipped = 0
        var review = 0
    }

    static func read(_ url: URL) throws -> File {
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        guard file.version == 1 else { throw DatabaseError("This seed file is from a newer Sable") }
        return file
    }

    /// `replace`: clear payments, accounts and everything built on them first. A copy of the current data is
    /// always saved as before-import.sqlite, so nothing is ever lost.
    static func run(_ file: File, replace: Bool) throws -> Outcome {
        let db = Database.shared
        try db.saveCopy(named: "before-import.sqlite")
        let dates = ISO8601DateFormatter()
        var outcome = Outcome()
        try db.transaction {
            if replace { db.clearMoneyData() }
            var accounts: [String: Int64] = [:]
            for account in file.accounts {
                let id = db.accountId(bank: account.bank, last4: account.last4, isCard: false)
                db.setAccountDisabled(id, account.disabled)
                accounts[account.last4] = id
            }
            for category in file.categories { _ = db.categoryId(path: category.path, icon: category.icon, color: category.color) }
            for payee in file.payees {
                guard let key = SMSParser.payeeKey(vpa: nil, name: payee.name), db.payeeCategory(key) == nil else { continue }
                db.setPayeeCategory(key, db.categoryId(path: payee.category, icon: "square.grid.2x2", color: 0xA3A3A3))
            }
            for t in file.transactions {
                guard let date = dates.date(from: t.date), let account = accounts[t.account] else {
                    throw DatabaseError("A payment in the file has an unreadable date or account")
                }
                let parsed = ParsedTxn(
                    amount: t.amount, isCredit: t.credit, bank: nil, last4: t.account, isCard: false, channel: "UPI", ref: t.ref,
                    name: t.name, vpa: nil, date: date, balance: nil, kind: TxnKind(rawValue: t.kind) ?? .normal)
                switch db.insertTxn(account: account, raw: nil, parsed) {
                case .inserted(let id):
                    outcome.added += 1
                    if t.review {
                        db.run("UPDATE txns SET needs_review = 1 WHERE id = ?", id)
                        outcome.review += 1
                    }
                default:
                    outcome.skipped += 1
                }
            }
        }
        // A replace frees the old payments' pages; give the space back.
        if replace { db.exec("VACUUM") }
        ContactNames.matchAll()
        return outcome
    }
}
