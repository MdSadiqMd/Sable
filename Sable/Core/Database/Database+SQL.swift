import Foundation

extension Database {
    // Shared SQL. Most specific wins: this payment's own title/category, then an amount rule for the payee
    // ("AIRTEL at ₹299 is Mom's recharge"), then the payee map, then what the SMS said.

    /// Joins every query needs before using `nameSQL` or `categorySQL`. `rules` is unique on (payee, amount).
    static let joinsSQL = """
        LEFT JOIN payees p ON p.key = t.payee_key
        LEFT JOIN rules ru ON ru.payee_key = t.payee_key AND ru.amount = t.amount
        """
    static let nameSQL = "COALESCE(t.title, ru.title, \(payeeNameSQL))"
    static let payeeNameSQL = "COALESCE(p.name, t.cp_name, t.cp_vpa, \(fallbackNameSQL))"
    /// What to call a payment whose SMS names nobody: a reversal, an ATM withdrawal, a UPI payment.
    static let fallbackNameSQL = """
        CASE t.kind WHEN 'refund' THEN 'Refund' WHEN 'reversed' THEN 'Reversal' WHEN 'transfer' THEN 'Transfer'
        ELSE CASE t.channel WHEN 'ATM' THEN 'Cash withdrawal' WHEN 'Cash' THEN 'Cash' ELSE t.channel || ' payment' END END
        """
    /// Money lent sits in Lent and money borrowed in Borrowed, whatever else the payment is labelled.
    static let categorySQL =
        "CASE WHEN t.debt = 1 THEN \(lentCategory) WHEN t.debt = 2 THEN \(borrowedCategory) ELSE COALESCE(t.category_id, ru.category_id, p.category_id) END"
    /// Pay moved on for a run of months; binds two yyyymm parameters (first and last month).
    static let movedInMonthsSQL =
        "(t.is_credit = 0 AND t.kind = 'normal' AND t.hidden = 0 AND t.salary_month BETWEEN ? AND ?)"
    static let salaryCategory: Int64 = 15
    static let loanCategory: Int64 = 20
    static let lentCategory: Int64 = 18
    static let borrowedCategory: Int64 = 19
    /// A split bill counts only your share: friends' parts (`shared_out`) are money owed back, not spending.
    static let spendSQL = "CASE WHEN t.is_credit = 0 THEN t.amount - t.shared_out ELSE -t.amount END"
    /// Spending: ordinary debits minus refunds, and debts net of what came back (lent ₹500, repaid ₹200: ₹300 in
    /// Debt). Transfers, reversals and hidden payments don't count.
    /// Pay being moved on (salary_month set) is not spending: it shows under its category on the Overview, in the
    /// month the pay is for, but never in totals or the chart.
    static let spendWhere =
        "t.hidden = 0 AND t.salary_month IS NULL AND t.account_id NOT IN (SELECT id FROM accounts WHERE hidden = 1) AND ((t.is_credit = 0 AND t.kind = 'normal') OR t.kind = 'refund' OR (t.debt = 1 AND t.is_credit = 1 AND t.kind = 'normal'))"
    /// A category and everything nested under it, for `IN subtreeSQL`. Binds one parameter: the category id.
    static let subtreeSQL = """
        (WITH RECURSIVE sub(id) AS (SELECT ? UNION ALL SELECT c.id FROM categories c JOIN sub ON c.parent_id = sub.id) SELECT id FROM sub)
        """
}
