import Foundation

extension Database {
    /// Everything the Overview needs for a period of whole months.
    func dashboard(_ period: Period, now: Date = .now) -> DashboardData {
        var d = DashboardData()
        d.byDay = dailySpend(from: period.start, to: period.end)
        d.spent = max(0, d.byDay.values.reduce(0, +))
        d.byCategory = spendByCategory(from: period.start, to: period.end)
        d.moved = movedByCategory(period)
        let dayStart = Calendar.current.startOfDay(for: now)
        let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: dayStart) ?? now
        d.today = (
            max(0, total("SUM(\(Self.spendSQL))", where: Self.spendWhere, from: dayStart, to: dayEnd)),
            Int(total("SUM(NOT t.is_credit)", where: Self.spendWhere, from: dayStart, to: dayEnd))
        )
        return d
    }

    /// When the first payment happened, for the "All time" range.
    func firstPaymentDate() -> Date? {
        query("SELECT MIN(occurred_at) FROM txns") { $0.dateOrNil(0) }.first ?? nil
    }

    /// Net spending per month of a calendar year (1...12), for the month picker.
    func monthlySpend(year: Int) -> [Int: Int64] {
        let cal = Calendar.current
        guard let start = cal.date(from: DateComponents(year: year, month: 1, day: 1)),
            let end = cal.date(byAdding: .year, value: 1, to: start)
        else { return [:] }
        var months: [Int: Int64] = [:]
        for (day, amount) in dailySpend(from: start, to: end) { months[cal.component(.month, from: day), default: 0] += amount }
        return months.mapValues { max(0, $0) }
    }

    /// Net spending per local day. A day can be negative when a refund lands alone.
    /// SQLite hands back each local day as the epoch of its start, so no date text is parsed; startOfDay then
    /// pins it, in case the 'utc' step lands an hour off around a daylight-saving change.
    private func dailySpend(from: Date, to: Date) -> [Date: Int64] {
        let cal = Calendar.current
        var byDay: [Date: Int64] = [:]
        for (day, amount) in query(
            """
            SELECT strftime('%s', t.occurred_at, 'unixepoch', 'localtime', 'start of day', 'utc'), SUM(\(Self.spendSQL))
            FROM txns t WHERE \(Self.spendWhere) AND t.occurred_at >= ? AND t.occurred_at < ? GROUP BY 1
            """, from, to, row: { ($0.date(0), $0.int(1)) })
        {
            byDay[cal.startOfDay(for: day), default: 0] += amount
        }
        return byDay
    }

    private func total(_ aggregate: String, where filter: String, from: Date, to: Date) -> Int64 {
        query("SELECT COALESCE(\(aggregate), 0) FROM txns t WHERE \(filter) AND t.occurred_at >= ? AND t.occurred_at < ?", from, to) {
            $0.int(0)
        }.first ?? 0
    }
}
