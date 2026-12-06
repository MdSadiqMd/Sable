import SwiftUI

/// What comes in: each income source, and a month-by-month history of take-home pay with the changes marked.
/// Locked behind Face ID or the passcode, and locked again when you leave, so it's never on screen by accident.
/// Every figure is worked out from the entries (see IncomeBook), so an edit updates every month it touches.
struct IncomeView: View {
    @Environment(Store.self) private var store
    @State private var book = IncomeBook()
    @State private var spent: Int64 = 0
    @State private var editingSource: IncomeSource?
    @State private var addingSource = false
    @State private var editingMonth: MonthRef?
    @State private var asked = false

    struct MonthRef: Identifiable {
        let id: Int
    }

    private var now: Int { Date.now.monthKey }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Income") {
                if store.privateUnlocked {
                    HStack(spacing: 4) {
                        Button {
                            store.lockPrivate()
                        } label: {
                            Image(systemName: "eye.slash").font(.system(size: 14, weight: .semibold)).frame(width: 32, height: 32)
                        }
                        .accessibilityLabel("Hide income")
                        Menu {
                            Button("Income source", systemImage: "briefcase") { addingSource = true }
                            Button("Extra this month", systemImage: "gift") { editingMonth = MonthRef(id: now) }
                        } label: {
                            Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).frame(width: 32, height: 32)
                        }
                        .accessibilityLabel("Add income")
                    }
                }
            }
            if store.privateUnlocked {
                ScrollView { content.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24) }
                    .transition(.opacity)
            } else {
                PrivateLock(
                    title: "Your income is private",
                    message:
                        "Enter your phone's passcode to see or change it. The Overview only shows what's left, never the income itself."
                )
                .transition(.opacity)
            }
        }
        .task(id: store.version) {
            let db = Database.shared
            book = db.incomeBook()
            spent = db.dashboard(.thisMonth).spent
        }
        .task {
            // Ask once on arrival; after a cancel, the Unlock button is the way in.
            guard !asked, !store.privateUnlocked else { return }
            asked = true
            await store.unlockPrivate()
        }
        .onDisappear { store.lockPrivate() }
        .sheet(item: $editingSource) { IncomeSourceSheet(source: $0, book: book) }
        .sheet(isPresented: $addingSource) { IncomeSourceSheet(source: nil, book: book) }
        .sheet(item: $editingMonth) { IncomeMonthSheet(month: $0.id, book: book) }
    }

    @ViewBuilder
    private var content: some View {
        if book.sources.isEmpty && book.extras.isEmpty {
            EmptyState(
                symbol: "indianrupeesign",
                title: "Add what you earn",
                message:
                    "Add each income with its pay before tax and the tax taken off. Sable works out take-home and what's left each month, and keeps it hidden until you unlock it here.",
                action: ("Add income", { addingSource = true }))
        } else {
            VStack(alignment: .leading, spacing: 28) {
                hero
                sources
                history
            }
        }
    }

    private var hero: some View {
        let line = book.month(now)
        let left = line.map { $0.takeHome - spent }
        return VStack(alignment: .leading, spacing: 6) {
            Text("Take-home in \(Date.now.formatted(.dateTime.month(.wide)))").font(.footnote).foregroundStyle(Theme.label2)
            AmountText(paise: line?.takeHome ?? 0, size: 40)
            if let line, line.tax > 0 {
                Text("\(Money.format(line.gross)) before \(Money.format(line.tax)) tax").font(.footnote).foregroundStyle(Theme.muted)
            }
            if let left {
                Text(
                    left >= 0
                        ? "\(Money.format(left)) left after \(Money.format(spent)) spent" : "\(Money.format(-left)) more spent than earned"
                )
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(left >= 0 ? Theme.success : Theme.error)
                .padding(.top, 2)
            }
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Sources", action: ("Add", { addingSource = true }))
            VStack(spacing: 8) {
                ForEach(book.sources) { source in
                    Button {
                        editingSource = source
                    } label: {
                        sourceRow(source)
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    private func sourceRow(_ source: IncomeSource) -> some View {
        let line = book.line(source.id, in: now)
        let account = store.accounts.first { $0.id == source.accountId }
        let since = book.rates.filter { $0.sourceId == source.id }.map(\.start).min()
        return HStack(spacing: 12) {
            if let account {
                BankLogo(bank: account.bank, size: 36)
            } else {
                Image(systemName: source.isSalary ? "briefcase" : "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.success)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.07), in: .circle)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(
                    account.map { "Into \($0.title)" }
                        ?? since.flatMap { Date(monthKey: $0) }.map { "Since \($0.formatted(.dateTime.month(.abbreviated).year()))" } ?? ""
                )
                .font(.caption)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(line.map { $0.gross == 0 ? "Stopped" : Money.format($0.takeHome) } ?? "Not yet")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                if let line, line.tax > 0 {
                    Text("after \(Money.format(line.tax)) tax").font(.caption).monospacedDigit().foregroundStyle(Theme.label2)
                }
            }
        }
        .cell()
    }

    /// Newest month first, back to the first entry (at most a year). Each month's bar is its gross pay: take-home
    /// in mint, tax in rose, all to one scale, so raises, tax changes and bonuses stand out at a glance.
    private var history: some View {
        let first = max(book.firstMonth ?? now, Self.monthsBack(11, from: now))
        let months = Array(sequence(first: now) { $0 > first ? $0.previousMonthKey : nil })
        let peak = months.compactMap { book.month($0)?.gross }.max() ?? 1
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("By month")
            VStack(spacing: 6) {
                ForEach(months, id: \.self) { month in
                    Button {
                        editingMonth = MonthRef(id: month)
                    } label: {
                        monthRow(month, peak: peak)
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    private func monthRow(_ month: Int, peak: Int64) -> some View {
        let line = book.month(month)
        let date = Date(monthKey: month) ?? .now
        let notes = events(in: month)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(date.formatted(.dateTime.month(.abbreviated))).font(.subheadline.weight(.semibold))
                Text(String(month / 100)).font(.caption2).monospacedDigit().foregroundStyle(Theme.label2)
            }
            .frame(width: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    let width = geo.size.width * CGFloat(Double(line?.gross ?? 0) / Double(max(1, peak)))
                    let tax = line.map { CGFloat(Double($0.tax) / Double(max(1, $0.gross))) } ?? 0
                    HStack(spacing: 2) {
                        Capsule().fill(Theme.success.opacity(0.7)).frame(width: max(0, width * (1 - tax) - 1))
                        if tax > 0 { Capsule().fill(Theme.error.opacity(0.55)).frame(width: max(0, width * tax - 1)) }
                    }
                }
                .frame(height: 6)
                if !notes.isEmpty {
                    Text(notes.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            VStack(alignment: .trailing, spacing: 1) {
                Text(line.map { Money.format($0.takeHome) } ?? "—").font(.subheadline.weight(.semibold)).monospacedDigit()
                if let line, line.tax > 0 {
                    Text("−\(Money.format(line.tax)) tax").font(.caption2).monospacedDigit().foregroundStyle(Theme.label2)
                }
            }
            .frame(minWidth: 84, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.surface, in: .rect(cornerRadius: 14))
        .contentShape(.rect)
    }

    /// What changed in a month, in plain words: a source starting, stopping or changing pay, a one-month
    /// change to pay or tax, an extra. The source is named only when there's more than one.
    private func events(in month: Int) -> [String] {
        var notes: [String] = []
        let many = book.sources.count > 1
        for source in book.sources {
            let who = many ? "\(source.name) " : ""
            if let rate = book.rates.first(where: { $0.sourceId == source.id && $0.start == month }) {
                let before = book.rate(source.id, in: month.previousMonthKey)
                if let note = rate.note, !note.isEmpty {
                    notes.append(many ? "\(source.name): \(note)" : note)
                } else if before == nil {
                    notes.append("\(source.name) started")
                } else if rate.gross == 0 {
                    notes.append("\(source.name) stopped")
                } else if let before, before.gross != rate.gross {
                    let change = rate.gross - before.gross
                    notes.append("\(who)\(change > 0 ? "+" : "−")\(Money.format(abs(change)))")
                } else if let before, before.tax != rate.tax {
                    notes.append("\(who)tax now \(Money.format(rate.tax))".capitalizedFirst)
                }
            }
            if let change = book.overrides.first(where: { $0.sourceId == source.id && $0.month == month }) {
                if let note = change.note, !note.isEmpty {
                    notes.append(many ? "\(source.name): \(note)" : note)
                } else {
                    if let gross = change.gross { notes.append("\(who)paid \(Money.format(gross)) this month".capitalizedFirst) }
                    if let tax = change.tax { notes.append("\(who)tax \(Money.format(tax)) this month".capitalizedFirst) }
                }
            }
        }
        notes += book.extras.filter { $0.month == month }.map { "\($0.title) \(Money.format($0.gross))" }
        return notes
    }

    static func monthsBack(_ count: Int, from month: Int) -> Int {
        (0..<count).reduce(month) { key, _ in key.previousMonthKey }
    }
}

/// The locked state shared by the private pages (income, bank details).
struct PrivateLock: View {
    let title: String
    let message: String
    @Environment(Store.self) private var store

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock")
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 52, height: 52)
                .background(Color.white.opacity(0.07), in: .circle)
            VStack(spacing: 6) {
                Text(title).font(.headline)
                Text(message).font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
            VStack(spacing: 10) {
                PrimaryButton(title: "Enter passcode") { Task { await store.unlockPrivate() } }
                Button {
                    store.go(store.previousScreen == .income ? .dashboard : store.previousScreen)
                } label: {
                    Label("Go back", systemImage: "chevron.left")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(.rect)
                }
                .buttonStyle(.press)
            }
            .frame(maxWidth: 260)
            .padding(.top, 4)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension String {
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
