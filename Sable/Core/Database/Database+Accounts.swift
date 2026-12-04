import Foundation

extension Database {
    /// An account you already have with these digits, for SMS that don't name the bank (AutoPay
    /// notices, lender messages). Only a unique match counts, so two banks' ••1001 never get mixed.
    func existingAccount(last4: String) -> Int64? {
        let ids = query("SELECT COALESCE(merged_into, id) FROM accounts WHERE last4 = ? AND bank != 'Unknown'", last4) { $0.int(0) }
        return Set(ids).count == 1 ? ids.first : nil
    }


    /// Where a parsed message belongs. A debit card charges its bank account, so when the bank has exactly one
    /// bank account the card's payments go there; a credit card is an account of its own. With no number at all,
    /// the bank's only account is used, else nil (Review).
    func resolveAccount(bank: String?, last4: String?, isCard: Bool, creditCard: Bool) -> Int64? {
        if let last4, !isCard || creditCard { return accountId(bank: bank ?? "Unknown", last4: last4, isCard: creditCard) }
        if let only = singleBankAccount(bank: bank) { return only }
        return last4.map { accountId(bank: bank ?? "Unknown", last4: $0, isCard: isCard) }
    }

    /// Your one account in use (not disabled, hidden, a card or merged away), if there is exactly one: where a
    /// statement line goes when it doesn't say which account paid.
    func activeAccount() -> Int64? {
        let ids = query("SELECT id FROM accounts WHERE merged_into IS NULL AND hidden = 0 AND disabled = 0 AND is_card = 0") { $0.int(0) }
        return ids.count == 1 ? ids.first : nil
    }

    /// The bank's one and only bank account (not a card, not merged away), if it has exactly one.
    func singleBankAccount(bank: String?, excluding: Int64? = nil) -> Int64? {
        guard let bank else { return nil }
        let ids = query("SELECT id FROM accounts WHERE bank = ? AND is_card = 0 AND merged_into IS NULL AND id IS NOT ?", bank, excluding) {
            $0.int(0)
        }
        return ids.count == 1 ? ids.first : nil
    }

    func accountId(bank: String, last4: String, isCard: Bool) -> Int64 {
        if bank == "Unknown", let existing = existingAccount(last4: last4) { return existing }
        // ICICI writes one account as XX123 in some SMS and XX0123 in others: reuse a same-bank account
        // whose number ends the same way. Merged accounts resolve to the account they were merged into.
        let match = """
            SELECT COALESCE(merged_into, id) FROM accounts WHERE bank = ?1 AND (last4 = ?2
                OR (length(?2) = 3 AND last4 GLOB '[0-9]' || ?2)
                OR (length(last4) = 3 AND ?2 GLOB '[0-9]' || last4))
            ORDER BY last4 = ?2 DESC LIMIT 1
            """
        if let id = query(match, bank, last4, row: { $0.int(0) }).first { return id }
        run("INSERT INTO accounts(bank, last4, is_card) VALUES(?,?,?)", bank, last4, isCard)
        return lastId
    }

    func accounts() -> [AccountRow] {
        query(
            """
            SELECT a.id, a.bank, a.last4, a.is_card, a.nickname, a.disabled, a.hidden,
                CASE WHEN a.balance IS NULL THEN NULL ELSE a.balance + COALESCE((SELECT SUM(CASE WHEN t.is_credit THEN t.amount ELSE -t.amount END)
                    FROM txns t WHERE t.account_id = a.id AND t.occurred_at > a.balance_at AND t.kind != 'reversed' AND t.dup_of IS NULL), 0) END,
                a.balance_at
            FROM accounts a
            WHERE a.merged_into IS NULL AND a.hidden = 0 AND (a.balance IS NOT NULL OR EXISTS(SELECT 1 FROM txns t WHERE t.account_id = a.id))
            ORDER BY a.disabled, a.is_card, a.bank, a.last4
            """
        ) {
            AccountRow(
                id: $0.int(0), bank: $0.text(1), last4: $0.text(2), isCard: $0.bool(3), nickname: $0.textOrNil(4), balance: $0.intOrNil(7),
                disabled: $0.bool(5), balanceAt: $0.dateOrNil(8))
        }
        .map { row in
            var row = row
            if !row.isCard, !row.disabled, let month = Calendar.current.dateInterval(of: .month, for: .now)?.start {
                row.untracked = untracked(account: row.id, since: month)
            }
            return row
        }
    }

    /// Spending the bank's own balances show but Sable has no record of, since `since`. Walks the account's
    /// payments in order: whenever one carries the balance its SMS stated, the last stated balance plus the payments
    /// recorded in between should equal it, and any shortfall is money that left unseen. Canara texts only about a
    /// quarter of UPI payments, so this is how the rest show up until a PhonePe statement fills them in. Money that
    /// came in unseen (a salary with no SMS) is a surplus and doesn't hide a shortfall elsewhere.
    func untracked(account: Int64, since: Date) -> Int64 {
        let from =
            query(
                "SELECT occurred_at FROM txns WHERE account_id = ? AND balance_after IS NOT NULL AND dup_of IS NULL AND occurred_at <= ? ORDER BY occurred_at DESC LIMIT 1",
                account, since
            ) { $0.date(0) }.first ?? since
        let rows = query(
            """
            SELECT CASE WHEN is_credit THEN amount ELSE -amount END, balance_after FROM txns
            WHERE account_id = ? AND occurred_at >= ? AND kind != 'reversed' AND dup_of IS NULL ORDER BY occurred_at, id
            """, account, from
        ) { ($0.int(0), $0.intOrNil(1)) }
        var last: Int64?
        var moved: Int64 = 0
        var missing: Int64 = 0
        for (net, balance) in rows {
            moved += net
            guard let balance else { continue }
            if let last { missing += max(last + moved - balance, 0) }
            last = balance
            moved = 0
        }
        return missing
    }

    /// Only moves the anchor forward in time, so a late-arriving older SMS can't overwrite a newer balance.
    func updateBalance(account: Int64, balance: Int64, at: Date) {
        run(
            "UPDATE accounts SET balance = ?, balance_at = ? WHERE id = ? AND (balance_at IS NULL OR balance_at <= ?)", balance, at,
            account, at)
    }

    func editAccount(_ id: Int64, nickname: String?, balance: Int64?) {
        run("UPDATE accounts SET nickname = ? WHERE id = ?", nickname, id)
        if let balance { run("UPDATE accounts SET balance = ?, balance_at = ? WHERE id = ?", balance, Date.now, id) }
    }

    /// For a debit card that shows up as its own account. Future SMS for it land in `target` too.
    func mergeAccount(_ source: Int64, into target: Int64) {
        transaction {
            run("UPDATE OR IGNORE txns SET account_id = ? WHERE account_id = ?", target, source)
            // Rows left behind carried the same reference on both accounts: the same payment twice.
            run(
                "UPDATE raw_messages SET status = 'ignored', note = 'Same payment as on the merged account' WHERE id IN (SELECT raw_id FROM txns WHERE account_id = ?)",
                source)
            run("DELETE FROM txns WHERE account_id = ?", source)
            run("UPDATE accounts SET merged_into = ? WHERE id = ? OR merged_into = ?", target, source, source)
            run("UPDATE mandates SET account_id = ? WHERE account_id = ?", target, source)
        }
    }

    func setAccountDisabled(_ id: Int64, _ disabled: Bool) {
        run("UPDATE accounts SET disabled = ? WHERE id = ?", disabled, id)
    }

    /// Not your account: it and its payments leave every list and total. Nothing is deleted.
    func setAccountHidden(_ id: Int64, _ hidden: Bool) {
        run("UPDATE accounts SET hidden = ? WHERE id = ?", hidden, id)
    }

    func hiddenAccounts() -> [AccountRow] {
        query("SELECT id, bank, last4, is_card, nickname, disabled FROM accounts WHERE hidden = 1 AND merged_into IS NULL") {
            AccountRow(
                id: $0.int(0), bank: $0.text(1), last4: $0.text(2), isCard: $0.bool(3), nickname: $0.textOrNil(4), balance: nil,
                disabled: $0.bool(5), hidden: true)
        }
    }

    /// Statement lines paid to one of your own accounts ("Bank Account XXXXXXXXXX5850") are transfers, not spending.
    func markOwnAccountTransfers() {
        for last4 in query(
            "SELECT last4 FROM accounts WHERE merged_into IS NULL AND hidden = 0 AND last4 GLOB '[0-9]*'", row: { $0.text(0) })
        {
            run(
                """
                UPDATE txns SET kind = 'transfer', needs_review = 0 WHERE kind = 'normal' AND payee_key IS NOT NULL
                    AND payee_key GLOB '*[X*]' || ? AND (payee_key GLOB 'X*' OR payee_key GLOB 'BANK ACCOUNT X*' OR payee_key GLOB '*[*]*')
                """, last4)
        }
    }

    /// Debit cards that showed up as accounts of their own fold into their bank's one account.
    func mergeDebitCards() {
        for (card, bank) in query(
            "SELECT id, bank FROM accounts WHERE is_card = 1 AND merged_into IS NULL", row: { ($0.int(0), $0.text(1)) })
        {
            if let own = singleBankAccount(bank: bank) { mergeAccount(card, into: own) }
        }
    }

    func cashAccount() -> Int64 { accountId(bank: "Cash", last4: "Cash", isCard: false) }

}
