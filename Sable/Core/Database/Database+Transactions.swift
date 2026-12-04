import Foundation

extension Database {
    enum TxnInsert {
        case inserted(Int64)
        case duplicate(String)
    }

    func insertTxn(account: Int64, raw: Int64?, _ p: ParsedTxn, categoryId: Int64? = nil, debt: Bool = false, note: String? = nil)
        -> TxnInsert
    {
        var dupOf: Int64?
        // Canara texts a card charge with its RRN, then "Auto-Pay ... processed" without one: the notice is that
        // charge, so it only tags it with the AutoPay instead of counting it again.
        if p.ref == nil, raw != nil, let key = p.mandateKey,
            let charge = query(
                """
                SELECT id FROM txns WHERE account_id = ?1 AND amount = ?2 AND is_credit = 0 AND ABS(occurred_at - ?3) <= ?4
                    AND ref IS NOT NULL AND raw_id IS NOT NULL ORDER BY ABS(occurred_at - ?3) LIMIT 1
                """, account, p.amount, p.date, Self.twinWindow(p.amount), row: { $0.int(0) }
            ).first
        {
            applyMandateDebit(txn: charge, key: key, name: p.name ?? "AutoPay", amount: p.amount, account: account, at: p.date)
            return .duplicate("Same payment as an earlier SMS")
        }
        // Without a reference the same payment can arrive twice: as two differently worded SMS (bank and app),
        // or as an SMS and a statement line. A statement line is the same payment: the SMS joins it as its
        // text. Between two SMS, equal balances prove one payment, different balances prove two; otherwise
        // ask in Review.
        if p.ref == nil, raw != nil,
            let twin = query(
                """
                SELECT t.id, t.balance_after, t.raw_id FROM txns t JOIN accounts a ON a.id = t.account_id
                WHERE t.amount = ?1 AND t.is_credit = ?2 AND ABS(t.occurred_at - ?3) <= ?6
                    AND (t.account_id = ?4 OR a.last4 = ?5) AND (t.raw_id IS NULL OR t.ref IS NULL)
                ORDER BY t.raw_id IS NOT NULL, ABS(t.occurred_at - ?3) LIMIT 1
                """, p.amount, p.isCredit, p.date, account, p.last4 ?? "-", Self.twinWindow(p.amount),
                row: { ($0.int(0), $0.intOrNil(1), $0.intOrNil(2)) }
            ).first
        {
            if twin.2 == nil {
                run("UPDATE txns SET raw_id = ?, balance_after = COALESCE(balance_after, ?) WHERE id = ?", raw, p.balance, twin.0)
                return .duplicate("Same payment as a statement line")
            }
            if let mine = p.balance, let theirs = twin.1 {
                if mine == theirs { return .duplicate("Same payment as an earlier SMS") }
            } else {
                dupOf = twin.0
            }
        }
        run(
            """
            INSERT OR IGNORE INTO txns(account_id, raw_id, amount, is_credit, channel, ref, cp_name, cp_vpa, occurred_at,
                balance_after, payee_key, category_id, kind, debt, note, dup_of)
            VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            """, account, raw, p.amount, p.isCredit, p.channel, p.ref, p.name, p.vpa, p.date, p.balance,
            SMSParser.payeeKey(vpa: p.vpa, name: p.name), categoryId, p.kind.rawValue, debt, note, dupOf)
        guard changes == 1 else {
            // The statement line with this reference came first: the SMS becomes its text, and its balance a
            // checkpoint for Database.untracked.
            if raw != nil, let ref = p.ref {
                run(
                    "UPDATE txns SET raw_id = ?, balance_after = COALESCE(balance_after, ?) WHERE account_id = ? AND ref = ? AND is_credit = ? AND raw_id IS NULL",
                    raw, p.balance, account, ref, p.isCredit)
                if changes == 1 { return .duplicate("Same payment as a statement line") }
            }
            return .duplicate("Duplicate of ref \(p.ref ?? "")")
        }
        let id = lastId
        if let ref = p.ref { pairByReference(id, ref: ref, account: account, isCredit: p.isCredit) }
        return .inserted(id)
    }

    /// How far apart two records of one payment can be: ten minutes; six hours from ₹1,000; a day from ₹10,000.
    /// A bank transfer's SMS can trail the app's record by hours, and two identical large payments in that time
    /// are rare.
    static func twinWindow(_ amount: Int64) -> Double { amount >= 1_000_000 ? 86_400 : amount >= 100_000 ? 6 * 3600 : 600 }

    /// Reference-less SMS rows that sit next to the statement line of the same payment: the line keeps the SMS
    /// as its text and the copy goes. Nearest pairs first, each row used once.
    func pairStatementTwins(window: Double, minAmount: Int64) {
        let pairs = query(
            """
            SELECT m.id, s.id, s.raw_id FROM txns s JOIN txns m ON m.account_id = s.account_id AND m.amount = s.amount
                AND m.is_credit = s.is_credit AND ABS(m.occurred_at - s.occurred_at) <= ?
                AND m.raw_id IS NULL AND m.ref IS NOT NULL
            WHERE s.raw_id IS NOT NULL AND s.ref IS NULL AND s.amount >= ? ORDER BY ABS(m.occurred_at - s.occurred_at)
            """, window, minAmount
        ) { ($0.int(0), $0.int(1), $0.int(2)) }
        var used: Set<Int64> = []
        for (statement, copy, raw) in pairs where !used.contains(statement) && !used.contains(copy) {
            run("UPDATE txns SET raw_id = ? WHERE id = ?", raw, statement)
            run("DELETE FROM txns WHERE id = ?", copy)
            used.formUnion([statement, copy])
        }
    }

    /// Same reference, opposite direction: on the same account it's a payment and its reversal (both
    /// cancel out); across your accounts it's a self-transfer (not spending or income). The twin may already
    /// be marked a transfer, when a statement import knew the other account was yours.
    private func pairByReference(_ id: Int64, ref: String, account: Int64, isCredit: Bool) {
        guard
            let (other, otherAccount) = query(
                "SELECT id, account_id FROM txns WHERE ref = ? AND is_credit = ? AND id != ? AND kind IN ('normal','refund','transfer') LIMIT 1",
                ref, !isCredit, id, row: { ($0.int(0), $0.int(1)) }
            ).first
        else { return }
        run("UPDATE txns SET kind = ? WHERE id IN (?, ?)", otherAccount == account ? "reversed" : "transfer", id, other)
    }

    private static let txnColumns = """
        SELECT t.id, t.amount, t.is_credit, t.channel, t.ref, \(nameSQL), COALESCE(t.cp_name, t.cp_vpa), t.cp_vpa, t.payee_key,
            t.occurred_at, t.account_id, COALESCE(a.nickname, CASE WHEN a.last4 GLOB '*[0-9]*' THEN a.bank || ' ••' || a.last4 ELSE a.bank END),
            \(categorySQL), t.kind, t.debt, t.hidden, t.note, t.title, r.body, COALESCE(r.seen_count, 1), t.dup_of, t.mandate_id,
            t.shared_out, t.share_id, t.salary_month
        FROM txns t
        JOIN accounts a ON a.id = t.account_id
        \(joinsSQL)
        LEFT JOIN raw_messages r ON r.id = t.raw_id
        """

    private static func txnRow(_ r: Row) -> TxnRow {
        TxnRow(
            id: r.int(0), amount: r.int(1), isCredit: r.bool(2), channel: r.text(3), ref: r.textOrNil(4), name: r.text(5),
            smsName: r.textOrNil(6), vpa: r.textOrNil(7), payeeKey: r.textOrNil(8), at: r.date(9), accountId: r.int(10),
            account: r.text(11), categoryId: r.intOrNil(12), kind: TxnKind(rawValue: r.text(13)) ?? .normal, debtKind: Int(r.int(14)),
            hidden: r.bool(15), note: r.textOrNil(16), title: r.textOrNil(17), raw: r.textOrNil(18), seenCount: Int(r.int(19)),
            dupOf: r.intOrNil(20), mandateId: r.intOrNil(21), sharedOut: r.int(22), shareId: r.intOrNil(23),
            salaryMonth: r.intOrNil(24).map(Int.init))
    }

    func txns(_ f: TxnFilter) -> [TxnRow] {
        var clauses: [String] = ["a.hidden = 0"]
        var args: [Any?] = []
        let search = f.search.trimmingCharacters(in: .whitespaces)
        if !search.isEmpty {
            clauses.append("(\(Self.nameSQL) LIKE ? OR t.cp_vpa LIKE ? OR t.ref LIKE ? OR t.note LIKE ?)")
            args += Array(repeating: "%\(search)%", count: 4)
        }
        switch f.mode {
        case .all: break
        case .spent: clauses.append("t.is_credit = 0")
        case .received: clauses.append("t.is_credit = 1")
        case .debts: clauses.append("t.debt = 1")
        case .uncategorized: clauses.append("\(Self.categorySQL) IS NULL")
        }
        if let a = f.account { clauses.append("t.account_id = ?"); args.append(a) }
        if let c = f.category { clauses.append("\(Self.categorySQL) IN \(Self.subtreeSQL)"); args.append(c) }
        if let p = f.payee { clauses.append("COALESCE(t.payee_key, '') = ?"); args.append(p) }
        if let m = f.mandate { clauses.append("t.mandate_id = ?"); args.append(m) }
        if let s = f.since { clauses.append("t.occurred_at >= ?"); args.append(s) }
        if let u = f.until {
            clauses.append("t.occurred_at < ?")
            args.append(u)
        }
        let filter = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        args.append(f.limit)
        return query("\(Self.txnColumns) \(filter) ORDER BY t.occurred_at DESC LIMIT ?", args: args, row: Self.txnRow)
    }

    func txn(_ id: Int64) -> TxnRow? {
        query("\(Self.txnColumns) WHERE t.id = ?", id, row: Self.txnRow).first
    }

    /// The category set on this payment itself (not from a rule or the payee map).
    func ownCategory(_ id: Int64) -> Int64? {
        query("SELECT category_id FROM txns WHERE id = ?", id) { $0.intOrNil(0) }.first ?? nil
    }

    func updateTxn(_ id: Int64, title: String?) { run("UPDATE txns SET title = ? WHERE id = ?", title, id) }
    func updateTxn(_ id: Int64, note: String?) { run("UPDATE txns SET note = ? WHERE id = ?", note, id) }
    func updateTxn(_ id: Int64, category: Int64?) {
        run("UPDATE txns SET category_id = ?, needs_review = needs_review AND ? IS NULL WHERE id = ?", category, category, id)
    }
    /// 0 none, 1 lent, 2 borrowed.
    func updateTxn(_ id: Int64, debt: Int) { run("UPDATE txns SET debt = ? WHERE id = ?", debt, id) }
    func updateTxn(_ id: Int64, hidden: Bool) { run("UPDATE txns SET hidden = ? WHERE id = ?", hidden, id) }
    func keepBoth(_ id: Int64) { run("UPDATE txns SET dup_of = NULL WHERE id = ?", id) }

    func deleteTxn(_ id: Int64) {
        run("UPDATE raw_messages SET status = 'ignored', note = 'Deleted by you' WHERE id = (SELECT raw_id FROM txns WHERE id = ?)", id)
        run("DELETE FROM txns WHERE id = ?", id)
    }

    /// The same SMS text arrived again later and it was really a second payment (no reference to tell them apart).
    func duplicateTxn(_ id: Int64) {
        run(
            """
            INSERT INTO txns(account_id, amount, is_credit, channel, cp_name, cp_vpa, occurred_at, payee_key, category_id, kind, debt, note)
            SELECT account_id, amount, is_credit, channel, cp_name, cp_vpa, occurred_at + 1, payee_key, category_id, kind, debt, 'Counted again from a repeated SMS'
            FROM txns WHERE id = ? AND ref IS NULL
            """, id)
        run("UPDATE raw_messages SET seen_count = 1 WHERE id = (SELECT raw_id FROM txns WHERE id = ?)", id)
    }

    func markSeenOnce(_ txnId: Int64) {
        run("UPDATE raw_messages SET seen_count = 1 WHERE id = (SELECT raw_id FROM txns WHERE id = ?)", txnId)
    }

    func possibleDuplicates() -> [TxnRow] {
        query("\(Self.txnColumns) WHERE t.dup_of IS NOT NULL ORDER BY t.occurred_at DESC", row: Self.txnRow)
    }

    /// SMS that arrived again minutes or days later. Only ones without a reference can be two payments.
    func repeatedSMS() -> [TxnRow] {
        query("\(Self.txnColumns) WHERE r.seen_count > 1 AND t.ref IS NULL ORDER BY t.occurred_at DESC", row: Self.txnRow)
    }

}
