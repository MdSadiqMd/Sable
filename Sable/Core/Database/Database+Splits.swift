import Foundation

extension Database {
    /// Saves a split. When you paid the bill (`txn`), friends' parts are stored on it as `shared_out`,
    /// so only your share counts as spending from now on.
    @discardableResult
    func createSplit(txn: Int64?, title: String, total: Int64, category: Int64?, theyOwe: Bool, people: [SplitPerson]) -> Int64 {
        transaction {
            run(
                "INSERT INTO splits(txn_id, title, total, category_id, created_at) VALUES(?, ?, ?, ?, ?)",
                txn, title, total, category, Date.now)
            let split = lastId
            for person in people where person.amount > 0 {
                run(
                    "INSERT INTO split_shares(split_id, name, phone, vpa, amount, they_owe) VALUES(?, ?, ?, ?, ?, ?)",
                    split, person.name, person.phone, person.vpa?.lowercased(), person.amount, theyOwe)
            }
            if let txn, theyOwe {
                run("UPDATE txns SET shared_out = ? WHERE id = ?", people.reduce(0) { $0 + $1.amount }, txn)
            }
            return split
        }
    }

    func splits() -> [SplitRow] {
        let shares = Dictionary(grouping: allShares(), by: \.splitId)
        return query("SELECT id, txn_id, title, total, category_id, created_at FROM splits ORDER BY created_at DESC") {
            SplitRow(
                id: $0.int(0), txnId: $0.intOrNil(1), title: $0.text(2), total: $0.int(3), categoryId: $0.intOrNil(4),
                createdAt: $0.date(5), shares: shares[$0.int(0)] ?? [])
        }
    }

    func split(_ id: Int64) -> SplitRow? { splits().first { $0.id == id } }

    func split(forTxn txn: Int64) -> SplitRow? {
        guard let id = query("SELECT id FROM splits WHERE txn_id = ? LIMIT 1", txn, row: { $0.int(0) }).first else { return nil }
        return split(id)
    }

    /// Settles a share, optionally with the payment that settled it. A repayment you receive is a transfer,
    /// not income: the bill already counted only your share.
    func settleShare(_ id: Int64, txn: Int64?) {
        transaction {
            run("UPDATE split_shares SET settled_at = ?, settled_txn = ? WHERE id = ?", Date.now, txn, id)
            guard let txn else { return }
            let (theyOwe, category, vpa, name) =
                query(
                    """
                    SELECT s.they_owe, sp.category_id, s.vpa, s.name FROM split_shares s JOIN splits sp ON sp.id = s.split_id
                    WHERE s.id = ?
                    """, id, row: { ($0.bool(0), $0.intOrNil(1), $0.textOrNil(2), $0.text(3)) }
                ).first ?? (true, nil, nil, "")
            run(
                "UPDATE txns SET share_id = ?, kind = CASE WHEN ? THEN 'transfer' ELSE kind END, category_id = COALESCE(category_id, ?) WHERE id = ?",
                id, theyOwe, category, txn)
            // Remember who this UPI ID belongs to, so their next payment is matched and named automatically.
            if let paid = query("SELECT cp_vpa FROM txns WHERE id = ?", txn, row: { $0.textOrNil(0) }).first ?? nil {
                if vpa == nil { run("UPDATE split_shares SET vpa = ? WHERE id = ?", paid, id) }
                addPayeeNameIfMissing(paid, name)
            }
        }
    }

    func unsettleShare(_ id: Int64) {
        transaction {
            run("UPDATE txns SET share_id = NULL, kind = CASE WHEN kind = 'transfer' THEN 'normal' ELSE kind END WHERE share_id = ?", id)
            run("UPDATE split_shares SET settled_at = NULL, settled_txn = NULL WHERE id = ?", id)
        }
    }

    func deleteSplit(_ id: Int64) {
        transaction {
            for share in allShares().filter({ $0.splitId == id && $0.isSettled }) { unsettleShare(share.id) }
            run("UPDATE txns SET shared_out = 0 WHERE id = (SELECT txn_id FROM splits WHERE id = ?)", id)
            run("DELETE FROM split_shares WHERE split_id = ?", id)
            run("DELETE FROM splits WHERE id = ?", id)
        }
    }

    /// Finds the open share a new payment settles. Same amount and direction is required; then the payer must be
    /// recognisable (UPI ID, phone number inside the UPI ID, or first name), unless only one share could match.
    /// Ambiguous cases are left for Review ("Who paid?") rather than guessed.
    func matchShare(txn: Int64, isCredit: Bool, amount: Int64, vpa: String?, name: String?, at: Date) -> ShareRow? {
        let candidates = allShares(
            where: "s.settled_at IS NULL AND s.amount = ? AND s.they_owe = ? AND sp.created_at <= ?", amount, isCredit, at + 86_400)
        guard !candidates.isEmpty else { return nil }
        let mobile = vpa.flatMap(ContactNames.mobile(in:))
        let words = Set((name ?? "").uppercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
        let recognised = candidates.filter { share in
            if let vpa, share.vpa == vpa.lowercased() { return true }
            if let mobile, let phone = share.phone, String(phone.filter(\.isNumber).suffix(10)) == mobile { return true }
            let first = share.name.uppercased().split(separator: " ").first.map(String.init) ?? ""
            return first.count >= 3 && words.contains(first)
        }
        let pick =
            recognised.count == 1
            ? recognised.first : (recognised.isEmpty && candidates.count == 1 && vpa == nil && name == nil ? candidates.first : nil)
        if let pick { settleShare(pick.id, txn: txn) }
        return pick
    }

    /// Recent incoming payments that equal an open share but couldn't be matched to one person.
    func unmatchedRepayments() -> [(txn: TxnRow, shares: [ShareRow])] {
        let open = allShares(where: "s.settled_at IS NULL AND s.they_owe = 1")
        guard !open.isEmpty else { return [] }
        let byAmount = Dictionary(grouping: open, by: \.amount)
        let since = Date.now.addingTimeInterval(-45 * 86_400)
        return txns(TxnFilter(mode: .received, since: since, limit: 200))
            .filter { $0.shareId == nil && $0.kind == .normal && byAmount[$0.amount] != nil }
            .map { ($0, byAmount[$0.amount] ?? []) }
    }

    func openShareTotals() -> (owedToYou: Int64, youOwe: Int64) {
        let sql = """
            SELECT COALESCE(SUM(CASE WHEN they_owe = 1 THEN amount END), 0), COALESCE(SUM(CASE WHEN they_owe = 0 THEN amount END), 0)
            FROM split_shares WHERE settled_at IS NULL
            """
        return query(sql, row: { ($0.int(0), $0.int(1)) }).first ?? (0, 0)
    }

    /// People you've paid by UPI recently, as quick picks when splitting.
    func recentPeople(limit: Int = 12) -> [SplitPerson] {
        query(
            """
            SELECT \(Self.payeeNameSQL), t.cp_vpa FROM txns t \(Self.joinsSQL)
            WHERE t.cp_vpa IS NOT NULL AND t.kind = 'normal' AND t.channel = 'UPI' AND t.mandate_id IS NULL
            GROUP BY t.cp_vpa ORDER BY MAX(t.occurred_at) DESC LIMIT ?
            """, limit
        ) { SplitPerson(name: $0.text(0), phone: ContactNames.mobile(in: $0.text(1)), vpa: $0.text(1)) }
    }

    private func allShares(where filter: String = "1", _ args: Any?...) -> [ShareRow] {
        query(
            """
            SELECT s.id, s.split_id, s.name, s.phone, s.vpa, s.amount, s.they_owe, s.settled_at
            FROM split_shares s JOIN splits sp ON sp.id = s.split_id WHERE \(filter) ORDER BY s.id
            """, args: args
        ) {
            ShareRow(
                id: $0.int(0), splitId: $0.int(1), name: $0.text(2), phone: $0.textOrNil(3), vpa: $0.textOrNil(4), amount: $0.int(5),
                theyOwe: $0.bool(6), settledAt: $0.dateOrNil(7))
        }
    }
}
