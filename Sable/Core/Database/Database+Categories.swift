import Foundation

extension Database {
    func categories() -> [CategoryRow] {
        query("SELECT id, name, icon, color, budget, parent_id FROM categories ORDER BY sort, id") {
            CategoryRow(
                id: $0.int(0), name: $0.text(1), icon: $0.text(2), color: UInt32(truncatingIfNeeded: $0.int(3)),
                budget: $0.intOrNil(4), parentId: $0.intOrNil(5))
        }
    }

    func saveCategory(id: Int64?, name: String, icon: String, color: UInt32, budget: Int64?, parent: Int64?) {
        if let id {
            run(
                "UPDATE categories SET name = ?, icon = ?, color = ?, budget = ?, parent_id = ? WHERE id = ?",
                name, icon, Int64(color), budget, parent, id)
        } else {
            run(
                """
                INSERT INTO categories(name, icon, color, budget, parent_id, sort)
                VALUES(?, ?, ?, ?, ?, (SELECT COALESCE(MAX(sort), 0) + 1 FROM categories))
                """, name, icon, Int64(color), budget, parent)
        }
    }

    /// Payments in the category become uncategorized; subcategories move up to its parent.
    func deleteCategory(_ id: Int64) {
        transaction {
            run("UPDATE categories SET parent_id = (SELECT parent_id FROM categories WHERE id = ?) WHERE parent_id = ?", id, id)
            for table in ["txns", "payees", "plans", "rules", "splits"] {
                run("UPDATE \(table) SET category_id = NULL WHERE category_id = ?", id)
            }
            run("DELETE FROM categories WHERE id = ?", id)
        }
    }

    /// Spending per category the payments are filed under (leaves). Callers roll these up to parents.
    func spendByCategory(from: Date, to: Date) -> [(id: Int64?, amount: Int64)] {
        query(
            """
            SELECT \(Self.categorySQL), SUM(\(Self.spendSQL)) FROM txns t \(Self.joinsSQL)
            WHERE \(Self.spendWhere) AND t.occurred_at >= ? AND t.occurred_at < ?
            GROUP BY 1 HAVING SUM(\(Self.spendSQL)) > 0 ORDER BY 2 DESC
            """, from, to
        ) { (id: $0.intOrNil(0), amount: $0.int(1)) }
    }

    /// Who you paid inside a category and everything nested under it (each hotel under Food), biggest first.
    /// Spending in the period by date, plus pay moved on for the period's months whenever it was dated (a 31 Oct
    /// transfer of November's pay belongs on November's page).
    func payees(inCategory id: Int64?, period: Period) -> [PayeeTotal] {
        let filter = id == nil ? "\(Self.categorySQL) IS NULL" : "\(Self.categorySQL) IN \(Self.subtreeSQL)"
        let args: [Any?] = (id == nil ? [] : [id]) + [period.start, period.end, period.start.monthKey, period.lastMonth.monthKey]
        return query(
            """
            SELECT COALESCE(t.payee_key, ''), \(Self.payeeNameSQL), SUM(\(Self.spendSQL)), COUNT(*), MAX(t.occurred_at)
            FROM txns t \(Self.joinsSQL)
            WHERE \(filter) AND ((\(Self.spendWhere) AND t.occurred_at >= ? AND t.occurred_at < ?) OR \(Self.movedInMonthsSQL))
            GROUP BY 1 ORDER BY 3 DESC
            """, args: args
        ) {
            PayeeTotal(key: $0.text(0), name: $0.text(1), total: $0.int(2), count: Int($0.int(3)), last: $0.date(4))
        }
    }

    /// The category at "Parent › Child", creating any missing level with the given look. Names match without
    /// regard to case, so "bills › mobile recharge" finds the built-in one.
    func categoryId(path: String, icon: String, color: UInt32) -> Int64 {
        var parent: Int64?
        for name in path.components(separatedBy: " › ") {
            let existing = query(
                "SELECT id FROM categories WHERE lower(name) = lower(?) AND parent_id IS ? ORDER BY id LIMIT 1", name, parent
            ) { $0.int(0) }.first
            if let existing {
                parent = existing
            } else {
                saveCategory(id: nil, name: name, icon: icon, color: color, budget: nil, parent: parent)
                parent = lastId
            }
        }
        return parent ?? 0
    }
}
