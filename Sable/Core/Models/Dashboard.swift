import Foundation

struct DashboardData {
    var spent: Int64 = 0
    /// Start of each local day -> net spending that day (refunds subtract).
    var byDay: [Date: Int64] = [:]
    var byCategory: [(id: Int64?, amount: Int64)] = []
    /// Today, whatever period is on screen.
    var today: (spent: Int64, payments: Int) = (0, 0)
    /// Pay for these months that was moved on, by category (Database.attributeSalaries): shown, never counted.
    var moved: [(id: Int64?, amount: Int64)] = []
}

/// One bar of the spending chart: a day when looking at one month, a month when looking at several.
struct SpendBucket: Identifiable, Hashable {
    let id: Int
    let date: Date
    let amount: Int64
    /// Still ahead (later this month); drawn as an empty slot so the whole period is visible.
    let upcoming: Bool

    /// Days of a single month, or months of a range. Every slot is present, spent or not.
    static func make(_ byDay: [Date: Int64], period: Period, now: Date = .now) -> [SpendBucket] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        if period.isSingleMonth {
            let days = cal.range(of: .day, in: .month, for: period.start)?.count ?? 30
            return (0..<days).map { offset in
                let day = cal.date(byAdding: .day, value: offset, to: period.start) ?? period.start
                return SpendBucket(id: offset + 1, date: day, amount: byDay[day] ?? 0, upcoming: day > today)
            }
        }
        return (0..<period.months).map { offset in
            let month = cal.date(byAdding: .month, value: offset, to: period.start) ?? period.start
            let next = cal.date(byAdding: .month, value: 1, to: month) ?? month
            let amount = byDay.filter { $0.key >= month && $0.key < next }.values.reduce(0, +)
            return SpendBucket(id: offset + 1, date: month, amount: amount, upcoming: month > today)
        }
    }

    /// Running total by day of month, through `through` days: [(1, ₹x), (2, ₹x+y), …].
    static func running(_ byDay: [Date: Int64], from start: Date, through days: Int) -> [(day: Int, total: Int64)] {
        let cal = Calendar.current
        var total: Int64 = 0
        return (0..<max(0, days)).map { offset in
            let day = cal.date(byAdding: .day, value: offset, to: start) ?? start
            total += byDay[day] ?? 0
            return (offset + 1, max(0, total))
        }
    }

    /// Average over the buckets that have happened (today counts), so a month in progress isn't diluted by
    /// days still to come.
    static func average(_ buckets: [SpendBucket]) -> Int64 {
        let past = buckets.filter { !$0.upcoming }
        guard !past.isEmpty else { return 0 }
        // Whole rupees: an average is an estimate, and "₹161.58 a day" is noise.
        let paise = Double(max(0, past.reduce(0) { $0 + $1.amount })) / Double(past.count)
        return Int64((paise / 100).rounded()) * 100
    }
}
