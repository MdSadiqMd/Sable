import Foundation

extension Database {
    /// Pay that lands on the 25th or later is for the next month. The payments that follow it within a week from
    /// the same account, any single one of ₹40,000 or more (the pay goes out in halves under the app's ₹1 lakh
    /// limit), a fifth of the pay or more, or to a bank account, in order, up to the pay amount, are the pay being
    /// moved on. They keep their category and kind but carry the pay's month (`salary_month`): the Overview shows
    /// them under that category in that month, blurred, and no total or chart counts them as spending. Runs on
    /// every reload; a pay is looked at again for eight days, so a transfer made later in the week is picked up.
    func attributeSalaries(now: Date = .now) {
        let credits = query(
            """
            SELECT t.id, t.account_id, t.amount, t.occurred_at, t.salary_month FROM txns t \(Self.joinsSQL)
            WHERE t.is_credit = 1 AND t.kind = 'normal' AND \(Self.categorySQL) = \(Self.salaryCategory)
                AND (t.salary_month IS NULL OR t.occurred_at > ?)
            """, now.timeIntervalSince1970 - 8 * 86_400
        ) { ($0.int(0), $0.int(1), $0.int(2), $0.date(3), $0.intOrNil(4)) }
        let cal = Calendar.current
        transaction {
            defer { attributeLargeMoves() }
            for (id, account, pay, at, tagged) in credits {
                let month = tagged.map(Int.init) ?? Self.salaryMonth(for: at)
                if tagged == nil { run("UPDATE txns SET salary_month = ? WHERE id = ?", month, id) }
                var moved: Int64 = 0
                // From the start of pay day: the app's record of a transfer can carry an earlier time than the SMS.
                let candidates = query(
                    """
                    SELECT id, amount, salary_month FROM txns WHERE account_id = ? AND is_credit = 0 AND kind = 'normal' AND id != ?
                        AND debt = 0 AND hidden = 0 AND occurred_at >= ? AND occurred_at < ?
                        AND (amount >= 4000000 OR amount * 5 >= ? OR payee_key GLOB 'BANK ACCOUNT*' OR channel IN ('NEFT', 'IMPS', 'RTGS'))
                    ORDER BY occurred_at
                    """, account, id, cal.startOfDay(for: at), at.addingTimeInterval(7 * 86_400), pay
                ) { ($0.int(0), $0.int(1), $0.intOrNil(2)) }
                for (txn, amount, taggedMonth) in candidates {
                    if taggedMonth.map(Int.init) == month {
                        moved += amount
                    } else if taggedMonth == nil, moved + amount <= pay {
                        run("UPDATE txns SET salary_month = ?, needs_review = 0 WHERE id = ?", month, txn)
                        moved += amount
                    }
                }
            }
        }
    }

    /// The pay itself may be missing (no SMS for it, as statements never carry bank credits), so a payment of
    /// ₹40,000 or more to a Loan or bank-account payee on the 25th or later, or the 1st to the 7th, is still the
    /// pay moving, for the month those days belong to.
    private func attributeLargeMoves() {
        let rows = query(
            """
            SELECT t.id, t.occurred_at FROM txns t \(Self.joinsSQL)
            WHERE t.is_credit = 0 AND t.kind = 'normal' AND t.debt = 0 AND t.hidden = 0 AND t.salary_month IS NULL AND t.amount >= 4000000
                AND (\(Self.categorySQL) = \(Self.loanCategory) OR t.payee_key GLOB 'BANK ACCOUNT*')
            """
        ) { ($0.int(0), $0.date(1)) }
        let cal = Calendar.current
        for (id, at) in rows {
            let day = cal.component(.day, from: at)
            guard day >= 25 || day <= 7 else { continue }
            run("UPDATE txns SET salary_month = ?, needs_review = 0 WHERE id = ?", Self.salaryMonth(for: at), id)
        }
    }

    /// yyyymm the pay is for: next month from the 25th on, else this one.
    static func salaryMonth(for date: Date) -> Int {
        let cal = Calendar.current
        let base = cal.component(.day, from: date) >= 25 ? (cal.date(byAdding: .month, value: 1, to: date) ?? date) : date
        return base.monthKey
    }

    /// Pay for the period's months that was moved on, by category: what the Overview adds to "Where it went".
    func movedByCategory(_ period: Period) -> [(id: Int64?, amount: Int64)] {
        query(
            """
            SELECT \(Self.categorySQL), SUM(t.amount) FROM txns t \(Self.joinsSQL)
            WHERE \(Self.movedInMonthsSQL) GROUP BY 1
            """, period.start.monthKey, period.lastMonth.monthKey
        ) { (id: $0.intOrNil(0), amount: $0.int(1)) }
    }
}
