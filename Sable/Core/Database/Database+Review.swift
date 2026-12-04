import Foundation

extension Database {
    /// Runs on every change, so each part reads a tiny partial index (raw_status, txns_dup, raw_repeat);
    /// the one join only runs in the rare case that some SMS has arrived twice.
    func reviewCount() -> Int {
        Int(
            query(
                """
                SELECT (SELECT COUNT(*) FROM raw_messages WHERE status = 'review')
                    + (SELECT COUNT(*) FROM txns WHERE dup_of IS NOT NULL)
                    + CASE WHEN EXISTS(SELECT 1 FROM raw_messages WHERE seen_count > 1)
                        THEN (SELECT COUNT(*) FROM txns t JOIN raw_messages r ON r.id = t.raw_id WHERE r.seen_count > 1 AND t.ref IS NULL)
                        ELSE 0 END
                """
            ) { $0.int(0) }.first ?? 0)
    }

    /// Imported payments Sable couldn't label, one row per payee, biggest money first. Labelling a payee, a
    /// payment or an amount rule clears the flag (see setPayeeCategory, updateTxn, setRule), so this groups one
    /// partial index and joins only the grouped rows for names: fast at any size.
    func reviewPayees() -> [ReviewPayee] {
        query(
            """
            SELECT g.payee_key, COALESCE(p.name, g.name), g.n, g.total, g.credits, g.last
            FROM (SELECT payee_key, MAX(cp_name) AS name, COUNT(*) AS n, SUM(amount) AS total, SUM(is_credit) AS credits,
                    MAX(occurred_at) AS last
                  FROM txns WHERE needs_review = 1 AND payee_key IS NOT NULL GROUP BY payee_key) g
            LEFT JOIN payees p ON p.key = g.payee_key
            ORDER BY g.total DESC
            """
        ) {
            ReviewPayee(
                key: $0.text(0), name: $0.text(1), count: Int($0.int(2)), total: $0.int(3), credits: Int($0.int(4)), last: $0.date(5))
        }
    }

    func reviewPayeeCount() -> Int {
        Int(query("SELECT COUNT(DISTINCT payee_key) FROM txns WHERE needs_review = 1") { $0.int(0) }.first ?? 0)
    }

    /// Leave a payee uncategorised and stop asking.
    func setAsideReview(_ payeeKey: String) {
        run("UPDATE txns SET needs_review = 0 WHERE payee_key = ?", payeeKey)
    }
}

struct ReviewPayee: Identifiable, Hashable {
    let key: String
    let name: String
    let count: Int
    let total: Int64
    let credits: Int
    let last: Date
    var id: String { key }
}
