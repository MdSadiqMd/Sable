import Foundation

extension Database {
    static let contactsCategory: Int64 = 17

    func setPayeeName(_ key: String, _ name: String?) {
        run("INSERT INTO payees(key, name) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET name = excluded.name", key, name)
    }

    func setPayeeCategory(_ key: String, _ category: Int64?) {
        run(
            "INSERT INTO payees(key, category_id) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET category_id = excluded.category_id", key,
            category)
        // Payments that followed the old map follow the new one; one-off overrides stay.
        run("UPDATE txns SET category_id = NULL WHERE payee_key = ? AND category_id = ?", key, category)
        if category != nil { run("UPDATE txns SET needs_review = 0 WHERE payee_key = ? AND needs_review = 1", key) }
    }

    /// First-time category for a known merchant. Never overrides a choice you made.
    func seedPayeeCategory(_ key: String, _ category: Int64) {
        run(
            "INSERT INTO payees(key, category_id) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET category_id = COALESCE(payees.category_id, excluded.category_id)",
            key, category)
    }

    /// Contact names fill in only where you haven't named the payee yourself.
    func addPayeeNameIfMissing(_ key: String, _ name: String) {
        run(
            "INSERT INTO payees(key, name) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET name = COALESCE(payees.name, excluded.name)", key,
            name)
    }

    /// Payees still missing a name or a category, with what the SMS or statement called them.
    func payeesToMatch() -> [(key: String, vpa: String?, name: String?, named: Bool)] {
        query(
            """
            SELECT t.payee_key, MAX(t.cp_vpa), COALESCE(p.name, MAX(t.cp_name)), p.name IS NOT NULL
            FROM txns t LEFT JOIN payees p ON p.key = t.payee_key
            WHERE t.payee_key IS NOT NULL AND (p.name IS NULL OR p.category_id IS NULL) GROUP BY t.payee_key
            """
        ) { ($0.text(0), $0.textOrNil(1), $0.textOrNil(2), $0.bool(3)) }
    }

    /// Files a payee under a category unless you already chose one, and takes them out of Review.
    func filePayee(_ key: String, under category: Int64) {
        seedPayeeCategory(key, category)
        run("UPDATE txns SET needs_review = 0 WHERE payee_key = ? AND needs_review = 1", key)
    }

    /// A contact outranks the fare rule: someone filed as Commute for small payments turns out to be a friend.
    func markContact(_ key: String) {
        let current = query("SELECT category_id FROM payees WHERE key = ?", key) { $0.intOrNil(0) }.first ?? nil
        if current == 4 { setPayeeCategory(key, Self.contactsCategory) } else { filePayee(key, under: Self.contactsCategory) }
    }

    /// Payees with no category yet, with what the SMS or statement called them.
    func uncategorisedPayees() -> [(key: String, vpa: String?, name: String?)] {
        query(
            """
            SELECT t.payee_key, MAX(t.cp_vpa), COALESCE(p.name, MAX(t.cp_name))
            FROM txns t LEFT JOIN payees p ON p.key = t.payee_key
            WHERE t.payee_key IS NOT NULL AND p.category_id IS NULL GROUP BY t.payee_key
            """
        ) { ($0.text(0), $0.textOrNil(1), $0.textOrNil(2)) }
    }

    /// Uncategorised payees whose every payment is an ordinary debit between `low` and `high` paise, with nothing
    /// ever received from them: the shape of an auto or cab fare paid to a driver.
    func fareLikePayees(low: Int64, high: Int64) -> [String] {
        query(
            """
            SELECT t.payee_key FROM txns t LEFT JOIN payees p ON p.key = t.payee_key
            WHERE t.payee_key IS NOT NULL AND p.category_id IS NULL
            GROUP BY t.payee_key
            HAVING MIN(t.amount) >= ? AND MAX(t.amount) <= ? AND SUM(t.is_credit) = 0 AND SUM(t.kind != 'normal') = 0
            """, low, high
        ) { $0.text(0) }
    }

    /// Payees whose name, yours or the bank's, contains `fragment`.
    func payeesNamed(like fragment: String) -> [String] {
        query(
            """
            SELECT DISTINCT t.payee_key FROM txns t LEFT JOIN payees p ON p.key = t.payee_key
            WHERE t.payee_key IS NOT NULL AND (instr(upper(COALESCE(p.name, '')), ?1) > 0 OR instr(upper(COALESCE(t.cp_name, '')), ?1) > 0)
            """, fragment.uppercased()
        ) { $0.text(0) }
    }

    /// One-off category on a set of payments (their own override, so the payee's category can differ).
    func setCategory(_ category: Int64, forCreditsOf payeeKey: String) {
        run("UPDATE txns SET category_id = ?, needs_review = 0 WHERE payee_key = ? AND is_credit = 1", category, payeeKey)
    }

    /// Names you've given payees (or contacts matching gave them).
    func payeeNames() -> [String] {
        query("SELECT name FROM payees WHERE name IS NOT NULL") { $0.text(0) }
    }

    func payeeVPAs() -> [String] {
        query("SELECT DISTINCT cp_vpa FROM txns WHERE cp_vpa IS NOT NULL") { $0.text(0) }
    }

    func payeeName(_ key: String) -> String? {
        query(
            "SELECT COALESCE(p.name, t.cp_name, t.cp_vpa) FROM txns t LEFT JOIN payees p ON p.key = t.payee_key WHERE t.payee_key = ? LIMIT 1",
            key
        ) { $0.textOrNil(0) }.first ?? nil
    }

    /// The name you set, without falling back to the SMS name.
    func payeeMapName(_ key: String) -> String? {
        query("SELECT name FROM payees WHERE key = ?", key) { $0.textOrNil(0) }.first ?? nil
    }

    func payeeCategory(_ key: String) -> Int64? {
        query("SELECT category_id FROM payees WHERE key = ?", key) { $0.intOrNil(0) }.first ?? nil
    }

    func payeeTotals(key: String, since: Date) -> (month: Int64, all: Int64, count: Int, received: Int64) {
        query(
            """
            SELECT COALESCE(SUM(CASE WHEN t.is_credit = 0 AND t.occurred_at >= ? THEN t.amount END), 0),
                COALESCE(SUM(CASE WHEN t.is_credit = 0 THEN t.amount END), 0), COUNT(*),
                COALESCE(SUM(CASE WHEN t.is_credit = 1 THEN t.amount END), 0)
            FROM txns t WHERE t.payee_key = ? AND t.hidden = 0 AND t.kind NOT IN ('reversed', 'transfer')
            """, since, key
        ) { ($0.int(0), $0.int(1), Int($0.int(2)), $0.int(3)) }.first ?? (0, 0, 0, 0)
    }

}
