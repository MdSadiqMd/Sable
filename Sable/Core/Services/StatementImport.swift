import Foundation
import PDFKit

/// Statements dropped in the Sable folder: PhonePe's CSV and Google Pay's PDF go straight in, matched by UPI
/// reference against what's already here, so re-exporting every month adds only what's new.
enum StatementImport {
    struct Outcome {
        var added = 0
        var review = 0
    }

    static func phonePe(_ url: URL) -> Outcome? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let lines = Statements.phonePe(text)
        return lines.isEmpty ? nil : run(lines)
    }

    static func googlePay(_ url: URL) -> Outcome? {
        guard let text = PDFDocument(url: url)?.string else { return nil }
        let lines = Statements.googlePay(text)
        return lines.isEmpty ? nil : run(lines)
    }

    private static func run(_ lines: [Statements.Line]) -> Outcome {
        let db = Database.shared
        var outcome = Outcome()
        db.transaction {
            for line in lines {
                guard let account = line.last4.flatMap(db.existingAccount(last4:)) ?? db.activeAccount() else { continue }
                let key = SMSParser.payeeKey(vpa: nil, name: line.name)
                if let key, let known = Merchants.category(name: line.name, vpa: nil, channel: "UPI", isCredit: line.isCredit) {
                    db.seedPayeeCategory(key, known)
                }
                let parsed = ParsedTxn(
                    amount: line.amount, isCredit: line.isCredit, bank: nil, last4: line.last4, isCard: false, channel: "UPI",
                    ref: line.ref, name: line.name, vpa: nil, date: line.at, balance: nil)
                guard case .inserted(let id) = db.insertTxn(account: account, raw: nil, parsed) else { continue }
                outcome.added += 1
                if db.query(
                    "SELECT 1 FROM txns t \(Database.joinsSQL) WHERE t.id = ? AND \(Database.categorySQL) IS NULL", id, row: { $0.int(0) }
                )
                .first != nil {
                    db.run("UPDATE txns SET needs_review = 1 WHERE id = ?", id)
                    outcome.review += 1
                }
            }
            db.markOwnAccountTransfers()
        }
        ContactNames.matchAll()
        return outcome
    }
}
