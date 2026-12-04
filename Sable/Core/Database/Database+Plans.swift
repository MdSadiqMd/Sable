import Foundation

extension Database {
    static func monthKey(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return (c.year ?? 0) * 100 + (c.month ?? 0)
    }

    func plans(month: Date) -> [PlanRow] {
        let end = Calendar.current.date(byAdding: .month, value: 1, to: month) ?? month
        return query(
            """
            SELECT id, title, payee_key, amount, day, category_id, active,
                COALESCE(paid_month = ?1, 0) OR EXISTS(SELECT 1 FROM txns t WHERE t.payee_key = plans.payee_key
                    AND t.is_credit = 0 AND t.occurred_at >= ?2 AND t.occurred_at < ?3)
            FROM plans ORDER BY active DESC, day
            """, Self.monthKey(month), month, end
        ) {
            PlanRow(
                id: $0.int(0), title: $0.text(1), payeeKey: $0.textOrNil(2), amount: $0.int(3), day: Int($0.int(4)),
                categoryId: $0.intOrNil(5), paid: $0.bool(7), active: $0.bool(6))
        }
    }

    func savePlan(id: Int64?, title: String, payeeKey: String?, amount: Int64, day: Int, category: Int64?, active: Bool) {
        if let id {
            run(
                "UPDATE plans SET title = ?, payee_key = ?, amount = ?, day = ?, category_id = ?, active = ? WHERE id = ?", title, payeeKey,
                amount, day, category, active, id)
        } else {
            run(
                "INSERT INTO plans(title, payee_key, amount, day, category_id, active) VALUES(?, ?, ?, ?, ?, ?)", title, payeeKey, amount,
                day, category, active)
        }
    }

    func markPlanPaid(_ id: Int64, month: Date, paid: Bool) {
        run("UPDATE plans SET paid_month = ? WHERE id = ?", paid ? Self.monthKey(month) : nil, id)
    }

    func deletePlan(_ id: Int64) { run("DELETE FROM plans WHERE id = ?", id) }

}
