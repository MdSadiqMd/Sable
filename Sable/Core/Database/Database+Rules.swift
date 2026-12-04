import Foundation

/// "Every ₹299 to AIRTEL is Mom's recharge": a name and category for one payee at one exact amount.
/// Applies to past and future payments automatically, because it's resolved in SQL (see joinsSQL).
struct RuleRow: Identifiable, Hashable {
    let id: Int64
    let payeeKey: String
    let amount: Int64
    let categoryId: Int64?
    let title: String?
}

extension Database {
    func rule(payee: String, amount: Int64) -> RuleRow? {
        rules(where: "payee_key = ? AND amount = ?", payee, amount).first
    }

    func rules(payee: String) -> [RuleRow] {
        rules(where: "payee_key = ? ORDER BY amount", payee)
    }

    /// Creates or updates the rule. A rule with neither a name nor a category is deleted.
    func setRule(payee: String, amount: Int64, category: Int64?, title: String?) {
        if category == nil && (title ?? "").isEmpty {
            run("DELETE FROM rules WHERE payee_key = ? AND amount = ?", payee, amount)
            return
        }
        run(
            """
            INSERT INTO rules(payee_key, amount, category_id, title) VALUES(?, ?, ?, ?)
            ON CONFLICT(payee_key, amount) DO UPDATE SET category_id = excluded.category_id, title = excluded.title
            """, payee, amount, category, title)
        if category != nil {
            run("UPDATE txns SET needs_review = 0 WHERE payee_key = ? AND amount = ? AND needs_review = 1", payee, amount)
        }
    }

    func deleteRule(_ id: Int64) { run("DELETE FROM rules WHERE id = ?", id) }

    private func rules(where filter: String, _ args: Any?...) -> [RuleRow] {
        query("SELECT id, payee_key, amount, category_id, title FROM rules WHERE \(filter)", args: args) {
            RuleRow(id: $0.int(0), payeeKey: $0.text(1), amount: $0.int(2), categoryId: $0.intOrNil(3), title: $0.textOrNil(4))
        }
    }
}
