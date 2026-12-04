import Foundation

extension Database {
    func applyMandate(_ e: MandateEvent, account: Int64?) {
        let status =
            switch e.kind {
            case .cancelled: "cancelled"
            case .paused: "paused"
            default: "active"
            }
        let nameKey = SMSParser.payeeKey(vpa: nil, name: e.name) ?? e.key
        let id =
            mandateId(key: e.key, nameKey: nameKey)
            ?? {
                run(
                    "INSERT INTO mandates(key, name, name_key, status, status_at) VALUES(?, ?, ?, ?, ?)", e.key, e.name, nameKey, status,
                    e.at)
                return lastId
            }()
        run(
            """
            UPDATE mandates SET name = CASE WHEN ? = 'AutoPay' THEN name ELSE ? END, amount = COALESCE(?, amount),
                frequency = COALESCE(?, frequency), account_id = COALESCE(?, account_id), next_due_at = COALESCE(?, next_due_at)
            WHERE id = ?
            """, e.name, e.name, e.amount, e.frequency, account, e.due, id)
        // Only a newer event changes status, so an old SMS pasted later can't revive a cancelled AutoPay.
        run("UPDATE mandates SET status = ?, status_at = ? WHERE id = ? AND status_at <= ?", status, e.at, id, e.at)
    }

    /// An AutoPay charge: proves the mandate is active and links the payment to it.
    func applyMandateDebit(txn: Int64, key: String, name: String, amount: Int64, account: Int64, at: Date) {
        let nameKey = SMSParser.payeeKey(vpa: nil, name: name) ?? key
        let id =
            mandateId(key: key, nameKey: nameKey)
            ?? {
                run("INSERT INTO mandates(key, name, name_key, status, status_at) VALUES(?, ?, ?, 'active', ?)", key, name, nameKey, at)
                return lastId
            }()
        run(
            """
            UPDATE mandates SET amount = ?, account_id = ?, last_debit_at = MAX(COALESCE(last_debit_at, 0), ?),
                next_due_at = CASE WHEN next_due_at <= ? + 172800 THEN NULL ELSE next_due_at END
            WHERE id = ?
            """, amount, account, at, at, id)
        run("UPDATE mandates SET status = 'active', status_at = ? WHERE id = ? AND status_at <= ?", at, id, at)
        run("UPDATE txns SET mandate_id = ? WHERE id = ?", id, txn)
    }

    private func mandateId(key: String, nameKey: String) -> Int64? {
        query("SELECT id FROM mandates WHERE key = ? OR name_key = ? ORDER BY key = ? DESC LIMIT 1", key, nameKey, key) { $0.int(0) }.first
    }

    func mandates() -> [MandateRow] {
        query(
            """
            SELECT m.id, m.name, m.amount, m.frequency, COALESCE(a.nickname, a.bank || ' ••' || a.last4), m.status, m.status_at,
                m.last_debit_at, m.next_due_at,
                (SELECT COUNT(*) FROM txns t WHERE t.mandate_id = m.id), (SELECT COALESCE(SUM(amount), 0) FROM txns t WHERE t.mandate_id = m.id)
            FROM mandates m LEFT JOIN accounts a ON a.id = m.account_id
            ORDER BY CASE m.status WHEN 'active' THEN 0 WHEN 'paused' THEN 1 ELSE 2 END, COALESCE(m.next_due_at, m.last_debit_at + 2592000, 9e18)
            """
        ) {
            MandateRow(
                id: $0.int(0), name: $0.text(1), amount: $0.intOrNil(2), frequency: $0.textOrNil(3), account: $0.textOrNil(4),
                status: $0.text(5), statusAt: $0.date(6), lastDebitAt: $0.dateOrNil(7), nextDueAt: $0.dateOrNil(8),
                charges: Int($0.int(9)), charged: $0.int(10))
        }
    }

    func setMandateStatus(_ id: Int64, _ status: String) {
        run("UPDATE mandates SET status = ?, status_at = ? WHERE id = ?", status, Date.now, id)
    }

    func renameMandate(_ id: Int64, _ name: String) { run("UPDATE mandates SET name = ? WHERE id = ?", name, id) }

    func deleteMandate(_ id: Int64) {
        run("UPDATE txns SET mandate_id = NULL WHERE mandate_id = ?", id)
        run("DELETE FROM mandates WHERE id = ?", id)
    }

}
