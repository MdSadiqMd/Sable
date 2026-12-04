import Foundation

extension Database {
    func incomeBook() -> IncomeBook {
        IncomeBook(
            sources: query("SELECT id, name, salary, account_id FROM income_sources ORDER BY salary DESC, id") {
                IncomeSource(id: $0.int(0), name: $0.text(1), isSalary: $0.bool(2), accountId: $0.intOrNil(3))
            },
            rates: query("SELECT source_id, start, gross, tax, note FROM income_rates ORDER BY start") {
                IncomeRate(sourceId: $0.int(0), start: Int($0.int(1)), gross: $0.int(2), tax: $0.int(3), note: $0.textOrNil(4))
            },
            overrides: query("SELECT source_id, month, gross, tax, note FROM income_overrides") {
                IncomeOverride(
                    sourceId: $0.int(0), month: Int($0.int(1)), gross: $0.intOrNil(2), tax: $0.intOrNil(3), note: $0.textOrNil(4))
            },
            extras: query("SELECT id, month, title, gross, tax FROM income_extras ORDER BY month DESC, id") {
                IncomeExtra(id: $0.int(0), month: Int($0.int(1)), title: $0.text(2), gross: $0.int(3), tax: $0.int(4))
            })
    }

    /// Creates a source when `id` is nil; returns its id.
    @discardableResult
    func saveIncomeSource(id: Int64?, name: String, isSalary: Bool, accountId: Int64?) -> Int64 {
        if let id {
            run("UPDATE income_sources SET name = ?, salary = ?, account_id = ? WHERE id = ?", name, isSalary, accountId, id)
            return id
        }
        run("INSERT INTO income_sources(name, salary, account_id) VALUES(?, ?, ?)", name, isSalary, accountId)
        return lastId
    }

    func deleteIncomeSource(_ id: Int64) {
        transaction {
            run("DELETE FROM income_rates WHERE source_id = ?", id)
            run("DELETE FROM income_overrides WHERE source_id = ?", id)
            run("DELETE FROM income_sources WHERE id = ?", id)
        }
    }

    func saveIncomeRate(_ rate: IncomeRate) {
        run(
            """
            INSERT INTO income_rates(source_id, start, gross, tax, note) VALUES(?, ?, ?, ?, ?)
            ON CONFLICT(source_id, start) DO UPDATE SET gross = excluded.gross, tax = excluded.tax, note = excluded.note
            """, rate.sourceId, rate.start, rate.gross, rate.tax, rate.note)
    }

    func deleteIncomeRate(source: Int64, start: Int) {
        run("DELETE FROM income_rates WHERE source_id = ? AND start = ?", source, start)
    }

    /// A one-month change; nil for both gross and tax removes it, so the month goes back to the usual.
    func saveIncomeOverride(_ change: IncomeOverride) {
        if change.gross == nil && change.tax == nil {
            run("DELETE FROM income_overrides WHERE source_id = ? AND month = ?", change.sourceId, change.month)
            return
        }
        run(
            """
            INSERT INTO income_overrides(source_id, month, gross, tax, note) VALUES(?, ?, ?, ?, ?)
            ON CONFLICT(source_id, month) DO UPDATE SET gross = excluded.gross, tax = excluded.tax, note = excluded.note
            """, change.sourceId, change.month, change.gross, change.tax, change.note)
    }

    func addIncomeExtra(month: Int, title: String, gross: Int64, tax: Int64) {
        run("INSERT INTO income_extras(month, title, gross, tax) VALUES(?, ?, ?, ?)", month, title, gross, tax)
    }

    func deleteIncomeExtra(_ id: Int64) {
        run("DELETE FROM income_extras WHERE id = ?", id)
    }
}
