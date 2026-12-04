import Foundation

extension Database {
    /// One row per person with any payment marked lent or borrowed: the kind of their latest marked payment,
    /// the balance still open (positive: owed to you), and the deadline you set.
    func debts() -> [DebtRow] {
        query(
            """
            SELECT COALESCE(t.payee_key, ''), COALESCE(p.name, t.cp_name, t.cp_vpa, 'Someone'),
                SUM(CASE WHEN t.is_credit = 0 THEN t.amount ELSE -t.amount END), MAX(t.occurred_at),
                (SELECT k.debt FROM txns k WHERE k.payee_key = t.payee_key AND k.debt > 0 ORDER BY k.occurred_at DESC LIMIT 1),
                d.due
            FROM txns t LEFT JOIN payees p ON p.key = t.payee_key LEFT JOIN debts d ON d.payee_key = t.payee_key
            WHERE t.debt > 0 GROUP BY 1 ORDER BY ABS(SUM(CASE WHEN t.is_credit = 0 THEN t.amount ELSE -t.amount END)) DESC, 4 DESC
            """
        ) { DebtRow(key: $0.text(0), name: $0.text(1), net: $0.int(2), last: $0.date(3), kind: Int($0.int(4)), due: $0.dateOrNil(5)) }
    }

    func setDebtDue(_ key: String, _ due: Date?) {
        if let due {
            run("INSERT INTO debts(payee_key, due) VALUES(?, ?) ON CONFLICT(payee_key) DO UPDATE SET due = excluded.due", key, due)
        } else {
            run("DELETE FROM debts WHERE payee_key = ?", key)
        }
    }
}
