import SwiftUI

/// One number, one chart, then the details: what you spent in the chosen months and when, then what's due,
/// where it went, your accounts and the latest payments.
struct DashboardView: View {
    @Environment(Store.self) private var store
    @State private var data = DashboardData()
    @State private var buckets: [SpendBucket] = []
    @State private var pace: [PaceLine.Point] = []
    @State private var book = IncomeBook()
    @State private var slices: [Slice] = []
    @State private var selected: Int?
    @State private var scrubbing = false
    @State private var upcoming: [Upcoming] = []
    @State private var debts: (owed: Int64, owe: Int64) = (0, 0)
    @State private var recent: [TxnRow] = []
    @State private var selectedTxn: TxnRow?
    @State private var loaded = false
    @State private var appeared = false

    private var cal: Calendar { .current }
    private var period: Period { store.period }
    private var average: Int64 { SpendBucket.average(buckets) }
    /// Income per bar, only once you've unlocked it; nil keeps it off the screen.
    private var incomeByBucket: [Int: Int64]? {
        guard store.privateUnlocked, !book.isEmpty else { return nil }
        return Dictionary(uniqueKeysWithValues: buckets.compactMap { b in book.month(b.date.monthKey).map { (b.id, $0.takeHome) } })
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Overview") { PeriodControl() }
            ScrollView {
                if loaded && recent.isEmpty && store.accounts.isEmpty {
                    EmptyDashboard().padding(16)
                } else {
                    content
                }
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(scrubbing)
        }
        .task(id: "\(period.start.timeIntervalSince1970)|\(period.months)|\(store.version)") { load() }
        .sheet(item: $selectedTxn) { TransactionSheet(txnId: $0.id) }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 20) {
                hero
                if period.isSingleMonth {
                    PaceLine(current: pace, days: buckets.count, start: period.start, selected: $selected, scrubbing: $scrubbing)
                } else {
                    SpendChart(
                        buckets: buckets, byMonth: true, average: average, income: incomeByBucket, hasIncome: !book.isEmpty,
                        toggleIncome: toggleIncome, selected: $selected, scrubbing: $scrubbing)
                }
            }
            .reveal(0, shown: appeared)
            if period.isThisMonth { summary.reveal(1, shown: appeared) }
            if !upcoming.isEmpty { UpcomingList(items: upcoming).reveal(2, shown: appeared) }
            if !slices.isEmpty {
                CategoryBreakdown(slices: slices, total: data.spent + data.moved.reduce(0) { $0 + $1.amount }).reveal(3, shown: appeared)
            }
            if !store.accounts.isEmpty { AccountsList().reveal(4, shown: appeared) }
            recentSection.reveal(5, shown: appeared)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 32)
    }

    // MARK: Hero

    /// The total for the period, or for the bar you're inspecting, with one line of context underneath.
    private var hero: some View {
        let bucket = period.isSingleMonth ? nil : selected.flatMap { id in buckets.first { $0.id == id } }
        let day = period.isSingleMonth ? selected.flatMap { day in pace.first { $0.day == day } } : nil
        return VStack(alignment: .leading, spacing: 6) {
            Text(day.map(byHeading) ?? bucket.map(heading) ?? period.spentLabel)
                .font(.footnote)
                .foregroundStyle(Theme.label2)
                .contentTransition(.opacity)
            AmountText(paise: day?.total ?? bucket?.amount ?? data.spent, size: 44)
            // Fixed height, so inspecting the chart never shifts it.
            Group {
                if let day {
                    byThen(day)
                } else {
                    context(bucket)
                }
            }
            .font(.footnote)
            .foregroundStyle(contextColor(bucket, day: day))
            .lineLimit(1)
            .frame(height: 18, alignment: .leading)
        }
    }

    private func byHeading(_ point: PaceLine.Point) -> String {
        let date = cal.date(byAdding: .day, value: point.day - 1, to: period.start) ?? period.start
        return cal.isDateInToday(date) ? "Spent so far" : "Spent by \(date.formatted(.dateTime.day().month(.abbreviated)))"
    }

    /// Show (after unlocking), hide, or go and add income.
    private func toggleIncome() {
        if store.privateUnlocked {
            store.lockPrivate()
        } else if book.isEmpty {
            store.go(.income)
        } else {
            Task { await store.unlockPrivate() }
        }
    }

    /// What that one day added to the running total.
    @ViewBuilder
    private func byThen(_ point: PaceLine.Point) -> some View {
        let that = buckets.first { $0.id == point.day }?.amount ?? 0
        Text(that > 0 ? "\(Money.format(that)) that day" : "Nothing spent that day")
    }

    /// Saved against income, once income is unlocked: for the bar you're inspecting, or for the whole range.
    private func saved(_ bucket: SpendBucket?) -> (spent: Int64, earned: Int64)? {
        guard !period.isSingleMonth, let income = incomeByBucket else { return nil }
        let bars = bucket.map { [$0] } ?? buckets.filter { !$0.upcoming }
        let counted = bars.filter { income[$0.id] != nil }
        guard !counted.isEmpty else { return nil }
        return (counted.reduce(0) { $0 + $1.amount }, counted.reduce(0) { $0 + (income[$1.id] ?? 0) })
    }

    private func contextColor(_ bucket: SpendBucket?, day: PaceLine.Point?) -> Color {
        guard day == nil, let saved = saved(bucket) else { return Theme.muted }
        return saved.spent <= saved.earned ? Theme.success : Theme.error
    }

    private func heading(_ bucket: SpendBucket) -> String {
        guard period.isSingleMonth else { return "Spent in \(bucket.date.formatted(.dateTime.month(.wide).year()))" }
        let day = bucket.date.dayLabel
        return day == "Today" || day == "Yesterday" ? "Spent \(day.lowercased())" : "Spent on \(day)"
    }

    @ViewBuilder
    private func context(_ bucket: SpendBucket?) -> some View {
        if let saved = saved(bucket) {
            let left = saved.earned - saved.spent
            if left >= 0 {
                Text("\(Money.format(left)) saved of \(Money.format(saved.earned)) earned")
            } else {
                Text("\(Money.format(-left)) more spent than \(Money.format(saved.earned)) earned")
            }
        } else if let bucket {
            let unit = period.isSingleMonth ? "day" : "month"
            let difference = bucket.amount - average
            if bucket.amount <= 0 {
                Text("Nothing spent")
            } else if average > 0, abs(difference) * 20 >= average {
                Text("\(Money.format(abs(difference))) \(difference > 0 ? "more" : "less") than your average \(unit)")
            } else {
                Text("About your average \(unit)")
            }
        } else if let biggest = buckets.max(by: { $0.amount < $1.amount }), biggest.amount > 0, buckets.filter({ $0.amount > 0 }).count > 1
        {
            Text(
                "Most on \(period.isSingleMonth ? biggest.date.formatted(.dateTime.day().month(.abbreviated)) : biggest.date.formatted(.dateTime.month(.wide))): \(Money.format(biggest.amount))"
            )
        }
    }

    // MARK: Sections

    /// Two figures only: what's in the bank and what went out today.
    private var summary: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                fact(
                    "Balance", store.bankTotal,
                    note: store.bankTotal == nil
                        ? "Add one below" : Self.inAccounts(store.accounts.filter { !$0.isCard && $0.balance != nil }.count))
                Rectangle().fill(Theme.border).frame(width: 1)
                fact(
                    "Spent today", data.today.spent,
                    note: data.today.payments == 0
                        ? "No payments yet" : "\(data.today.payments) payment\(data.today.payments == 1 ? "" : "s")")
            }
            .fixedSize(horizontal: false, vertical: true)
            if debts.owed > 0 || debts.owe > 0 {
                Rectangle().fill(Theme.border).frame(height: 1)
                Button {
                    store.go(.debts)
                } label: {
                    HStack(spacing: 6) {
                        Text(debts.owed >= debts.owe ? "Owed to you" : "You owe").foregroundStyle(Theme.muted)
                        Spacer()
                        Text(Money.format(max(debts.owed, debts.owe)))
                            .monospacedDigit()
                            .foregroundStyle(debts.owed >= debts.owe ? Theme.foreground : Theme.error)
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Theme.label2)
                    }
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .contentShape(.rect)
                }
                .buttonStyle(.press)
            }
        }
        .panel()
    }

    private static func inAccounts(_ count: Int) -> String { count == 1 ? "In 1 account" : "In \(count) accounts" }

    private func fact(_ label: String, _ paise: Int64?, note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote).foregroundStyle(Theme.muted)
            if let paise {
                AmountText(paise: paise, size: 20, color: paise < 0 ? Theme.error : Theme.foreground)
            } else {
                Text("—").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.label2)
            }
            Text(note).font(.footnote).foregroundStyle(Theme.label2).lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Recent", action: recent.isEmpty ? nil : ("See all", { store.go(.activity) }))
            VStack(spacing: 8) {
                ForEach(recent) { txn in
                    Button {
                        selectedTxn = txn
                    } label: {
                        TxnLine(txn: txn, showsDay: true).cell()
                    }
                    .buttonStyle(.press)
                }
                if recent.isEmpty {
                    Text(period.isThisMonth ? "No payments yet this month." : "No payments in \(period.title).").font(.footnote)
                        .foregroundStyle(Theme.muted).padding(14)
                }
            }
        }
    }

    // MARK: Data

    private func load() {
        let db = Database.shared
        let fresh = db.dashboard(period)
        let newBuckets = SpendBucket.make(fresh.byDay, period: period)
        // Subcategories roll up into their top-level category here; the category screen breaks them down.
        let moved = store.rollUp(fresh.moved)
        let newSlices = store.rollUp(fresh.byCategory + fresh.moved)
            .filter { $0.key == nil || store.category($0.key)?.parentId == nil }
            .map { Slice(id: $0.key ?? -1, category: store.category($0.key), value: $0.value, moved: moved[$0.key] ?? 0) }
            .sorted { $0.value > $1.value }

        // Bars rise from zero the first time; later periods morph from the current shape.
        if !loaded {
            buckets = newBuckets.map { SpendBucket(id: $0.id, date: $0.date, amount: 0, upcoming: $0.upcoming) }
            slices = newSlices
            loaded = true
        }
        if selected.map({ id in !newBuckets.contains { $0.id == id } }) ?? false || buckets.count != newBuckets.count { selected = nil }
        let through = newBuckets.filter { !$0.upcoming }.count
        let line = SpendBucket.running(fresh.byDay, from: period.start, through: through).map {
            PaceLine.Point(day: $0.day, total: $0.total)
        }
        book = db.incomeBook()
        withAnimation(Theme.chart) {
            pace = line
            buckets = newBuckets
            slices = newSlices
            data = fresh
        }

        recent = db.txns(TxnFilter(since: period.start, until: period.end, limit: 5))
        let nets = db.debts().map(\.net)
        let shares = db.openShareTotals()
        debts = (nets.filter { $0 > 0 }.reduce(0, +) + shares.owedToYou, -nets.filter { $0 < 0 }.reduce(0, +) + shares.youOwe)
        upcoming = period.isThisMonth ? Upcoming.load(month: period.start) : []
        if !appeared { appeared = true }
    }
}

/// First run: what Sable does and the two ways to get data in.
private struct EmptyDashboard: View {
    @Environment(Store.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            IconTile(symbol: "indianrupeesign", color: Theme.foreground, size: 44)
            VStack(alignment: .leading, spacing: 6) {
                Text("Every rupee, in one place").font(.title3.weight(.semibold))
                Text(
                    "Sable reads your bank SMS on this phone, with no servers and no internet. Set up automatic capture once, or paste a few SMS to try it."
                )
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
            }
            PrimaryButton(title: "Set up automatic capture") { store.go(.settings) }
            GhostButton(title: "Paste an SMS", systemImage: "text.badge.plus") { store.go(.activity) }
        }
        .padding(18)
        .panel()
    }
}
