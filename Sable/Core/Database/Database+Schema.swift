import Foundation
import SQLite3

extension Database {
    func migrate() {
        let version = query("PRAGMA user_version") { $0.int(0) }.first ?? 0
        if version < 1 { exec(Self.v1) }
        if version < 2 {
            transaction {
                exec(Self.v2)
                // Payee keys are computed in Swift so old and new rows normalise names the same way.
                for (id, vpa, name) in query("SELECT id, cp_vpa, cp_name FROM txns", row: { ($0.int(0), $0.textOrNil(1), $0.textOrNil(2)) })
                {
                    run("UPDATE txns SET payee_key = ? WHERE id = ?", SMSParser.payeeKey(vpa: vpa, name: name), id)
                }
                exec("PRAGMA user_version = 2")
            }
        }
        if version < 3 {
            exec("UPDATE categories SET icon = 'tv' WHERE id = 7 AND icon = 'repeat'; PRAGMA user_version = 3;")
        }
        if version < 4 {
            transaction { exec(Self.v4) }
        }
        if version < 5 {
            transaction { exec(Self.v5) }
        }
        if version < 6 {
            transaction { exec(Self.v6) }
        }
        if version < 7 {
            transaction { exec(Self.v7) }
        }
        if version < 8 {
            transaction { exec(Self.v8) }
        }
        if version < 9 {
            transaction { exec(Self.v9) }
        }
        if version < 10 {
            transaction { exec(Self.v10) }
        }
        if version < 11 {
            transaction { exec(Self.v11) }
        }
        if version < 12 {
            transaction { exec(Self.v12) }
        }
        if version < 13 {
            // Rebuilding raw_messages means dropping the old table; with foreign keys on, that would blank
            // every txns.raw_id that points at it.
            exec("PRAGMA foreign_keys = OFF")
            transaction {
                exec(Self.v13)
                for (id, body) in query("SELECT id, body FROM raw_messages", row: { ($0.int(0), $0.text(1)) }) {
                    run("UPDATE raw_messages SET body_hash = ? WHERE id = ?", body.stableHash, id)
                }
                exec("CREATE INDEX raw_hash ON raw_messages(body_hash); PRAGMA user_version = 13")
            }
            exec("PRAGMA foreign_keys = ON")
        }
        if version < 14 {
            // Debt as a category: money lent (and borrowed) shows under it in Categories, net of repayments.
            exec(
                "INSERT OR IGNORE INTO categories(id, name, icon, color, sort) VALUES (\(Self.lentCategory), 'Debt', 'arrow.uturn.backward', 0xF59E0B, 18); PRAGMA user_version = 14"
            )
        }
        if version < 15 {
            transaction {
                pairStatementTwins(window: 600, minAmount: 0)
                exec("PRAGMA user_version = 15")
            }
        }
        if version < 16 {
            // accounts.hidden: not yours (someone else's account texting this phone). Also clears payee names an
            // older parser took from boilerplate ("report cyber fraud") or statements left meaningless ("User").
            transaction {
                exec(
                    """
                    ALTER TABLE accounts ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0;
                    UPDATE txns SET cp_name = NULL, payee_key = NULL, needs_review = 0
                        WHERE payee_key IN ('REPORT CYBER FRAUD', 'USER', 'X', 'REPORT FRAUD');
                    DELETE FROM payees WHERE key IN ('REPORT CYBER FRAUD', 'USER', 'X', 'REPORT FRAUD');
                    PRAGMA user_version = 16;
                    """)
            }
        }
        if version < 17 {
            // Two kinds of debt: Lent (you gave it, it comes back) and Borrowed (you took it, you return it), each a
            // category, with a deadline per person. txns.debt: 1 lent, 2 borrowed; existing flags take the kind the
            // person's balance implies. A "Loan" category you made is the same thing as Lent and folds into it.
            transaction {
                exec(
                    """
                    UPDATE categories SET name = 'Lent', icon = 'arrow.up.right.circle', color = 0xF59E0B WHERE id = \(Self.lentCategory);
                    INSERT OR IGNORE INTO categories(id, name, icon, color, sort) VALUES (\(Self.borrowedCategory), 'Borrowed', 'arrow.down.left.circle', 0xF87171, 19);
                    UPDATE payees SET category_id = \(Self.lentCategory) WHERE category_id IN (SELECT id FROM categories WHERE name = 'Loan');
                    UPDATE txns SET category_id = \(Self.lentCategory) WHERE category_id IN (SELECT id FROM categories WHERE name = 'Loan');
                    UPDATE rules SET category_id = \(Self.lentCategory) WHERE category_id IN (SELECT id FROM categories WHERE name = 'Loan');
                    UPDATE plans SET category_id = \(Self.lentCategory) WHERE category_id IN (SELECT id FROM categories WHERE name = 'Loan');
                    DELETE FROM categories WHERE name = 'Loan';
                    CREATE TABLE debts(payee_key TEXT PRIMARY KEY, due REAL);
                    UPDATE txns SET debt = 2 WHERE debt = 1 AND payee_key IN (
                        SELECT payee_key FROM txns WHERE debt = 1 GROUP BY payee_key
                        HAVING SUM(CASE WHEN is_credit = 0 THEN amount ELSE -amount END) < 0);
                    PRAGMA user_version = 17;
                    """)
            }
        }
        if version < 18 {
            // Pay attribution (see attributeSalaries), and the wider twin window for large amounts, applied to
            // what's already here.
            transaction {
                exec("ALTER TABLE txns ADD COLUMN salary_month INTEGER")
                pairStatementTwins(window: Self.twinWindow(100_000), minAmount: 100_000)
                exec("PRAGMA user_version = 18")
            }
        }
        if version < 19 {
            transaction {
                pairStatementTwins(window: Self.twinWindow(1_000_000), minAmount: 1_000_000)
                exec("PRAGMA user_version = 19")
            }
        }
        if version < 20 {
            // Loan is its own category again (what you repay), apart from Lent (what comes back to you): what v17
            // folded into Lent moves back. Pay moved on keeps its category and kind; v18 had made it transfers.
            transaction {
                exec(
                    """
                    INSERT OR IGNORE INTO categories(id, name, icon, color, sort) VALUES (\(Self.loanCategory), 'Loan', 'building.columns', 0xF59E0B, 20);
                    UPDATE payees SET category_id = \(Self.loanCategory) WHERE category_id = \(Self.lentCategory);
                    UPDATE txns SET category_id = \(Self.loanCategory) WHERE category_id = \(Self.lentCategory);
                    UPDATE rules SET category_id = \(Self.loanCategory) WHERE category_id = \(Self.lentCategory);
                    UPDATE plans SET category_id = \(Self.loanCategory) WHERE category_id = \(Self.lentCategory);
                    UPDATE txns SET kind = 'normal' WHERE kind = 'transfer' AND salary_month IS NOT NULL AND is_credit = 0;
                    """)
                markOwnAccountTransfers()
                exec("PRAGMA user_version = 20")
            }
        }
        if version < 21 {
            // Accounts an older parser invented: ones with no number (from payment-app copies of bank SMS), debit
            // card numbers taken for accounts, and an SBI account that texts this phone but isn't the owner's.
            transaction {
                exec(
                    """
                    UPDATE raw_messages SET status = 'ignored', note = 'Payment app copy'
                        WHERE id IN (SELECT raw_id FROM txns WHERE account_id IN (SELECT id FROM accounts WHERE last4 = '????'));
                    DELETE FROM txns WHERE account_id IN (SELECT id FROM accounts WHERE last4 = '????');
                    DELETE FROM accounts WHERE last4 = '????';
                    UPDATE accounts SET hidden = 1 WHERE bank = 'SBI' AND last4 = '9764';
                    """)
                for (card, bank) in [("3070", "Canara"), ("5704", "HDFC")] {
                    if let id = query(
                        "SELECT id FROM accounts WHERE bank = ? AND last4 = ? AND merged_into IS NULL", bank, card, row: { $0.int(0) }
                    ).first,
                        let own = singleBankAccount(bank: bank, excluding: id)
                    {
                        mergeAccount(id, into: own)
                    }
                }
                exec("PRAGMA user_version = 21")
            }
        }
        if version < 22 {
            // Payments whose SMS an older parser read without a payer or payee name get the name the parser finds
            // now (a NEFT payer like "DECENTRO TECH ESCROW ACCOUNT"), and the category that name implies.
            transaction {
                let nameless = query(
                    "SELECT t.id, r.body, r.sender FROM txns t JOIN raw_messages r ON r.id = t.raw_id WHERE t.cp_name IS NULL AND t.payee_key IS NULL AND t.cp_vpa IS NULL",
                    row: { ($0.int(0), $0.text(1), $0.textOrNil(2)) })
                for (id, body, sender) in nameless {
                    guard case .txn(let p) = SMSParser.parse(body, sender: sender, receivedAt: .now), let name = p.name else { continue }
                    let key = SMSParser.payeeKey(vpa: nil, name: name)
                    run("UPDATE txns SET cp_name = ?, payee_key = ? WHERE id = ?", name, key, id)
                    if let key, let category = Merchants.category(name: name, vpa: nil, channel: p.channel, isCredit: p.isCredit) {
                        seedPayeeCategory(key, category)
                    }
                }
                // Pay attribution is recomputed from scratch on the next reload: tags an earlier rule left are dropped.
                exec("UPDATE txns SET salary_month = NULL; PRAGMA user_version = 22")
            }
        }
        if version < 23 {
            // Getting around day to day is Commute (autos, cabs, buses, fuel, parking); Travel stays for trips.
            exec("UPDATE categories SET name = 'Commute', icon = 'bus' WHERE id = 4 AND name = 'Transport'; PRAGMA user_version = 23")
        }
        if version < 24 {
            // "Auto-Pay ... processed" notices were counted a second time next to the card charge's own SMS
            // (see insertTxn). The charge keeps the AutoPay link; the copy goes.
            transaction {
                let copies = query(
                    """
                    SELECT d.id, c.id, d.amount, d.account_id, d.occurred_at, COALESCE(d.cp_name, 'AutoPay') FROM txns d
                    JOIN raw_messages r ON r.id = d.raw_id AND r.body LIKE '%auto-pay%' AND r.body LIKE '%processed%'
                    JOIN txns c ON c.account_id = d.account_id AND c.amount = d.amount AND c.is_credit = 0 AND c.ref IS NOT NULL
                        AND c.raw_id IS NOT NULL AND ABS(c.occurred_at - d.occurred_at) <= 600
                    WHERE d.ref IS NULL AND d.is_credit = 0
                    """
                ) { ($0.int(0), $0.int(1), $0.int(2), $0.int(3), $0.date(4), $0.text(5)) }
                for (copy, charge, amount, account, at, name) in copies {
                    run("DELETE FROM txns WHERE id = ?", copy)
                    let key = SMSParser.payeeKey(vpa: nil, name: name) ?? "autopay"
                    applyMandateDebit(txn: charge, key: key, name: name, amount: amount, account: account, at: at)
                }
                exec("PRAGMA user_version = 24")
            }
        }
        if version < 25 {
            // SMS that joined a statement line kept only their text, not the balance they state; the balances are
            // the checkpoints Database.untracked compares against.
            transaction {
                let rows = query(
                    """
                    SELECT t.id, r.body, r.sender, r.received_at FROM txns t JOIN raw_messages r ON r.id = t.raw_id
                    WHERE t.balance_after IS NULL
                    """
                ) { ($0.int(0), $0.text(1), $0.textOrNil(2), $0.date(3)) }
                for (id, body, sender, at) in rows {
                    if case .txn(let p) = SMSParser.parse(body, sender: sender, receivedAt: at), let balance = p.balance {
                        run("UPDATE txns SET balance_after = ? WHERE id = ?", balance, id)
                    }
                }
                exec("PRAGMA user_version = 25")
            }
        }
    }

    // raw_messages keeps every SMS exactly as received, so a parser fix can re-read old ones.
    private static let v1 = """
        CREATE TABLE IF NOT EXISTS raw_messages(
            id INTEGER PRIMARY KEY, body TEXT NOT NULL UNIQUE, source TEXT NOT NULL,
            received_at REAL NOT NULL, status TEXT NOT NULL, note TEXT);
        CREATE TABLE IF NOT EXISTS accounts(
            id INTEGER PRIMARY KEY, bank TEXT NOT NULL, last4 TEXT NOT NULL, is_card INTEGER NOT NULL DEFAULT 0,
            nickname TEXT, balance INTEGER, balance_at REAL, UNIQUE(bank, last4));
        CREATE TABLE IF NOT EXISTS txns(
            id INTEGER PRIMARY KEY,
            account_id INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
            raw_id INTEGER REFERENCES raw_messages(id) ON DELETE SET NULL,
            amount INTEGER NOT NULL, is_credit INTEGER NOT NULL, channel TEXT NOT NULL, ref TEXT,
            cp_name TEXT, cp_vpa TEXT, occurred_at REAL NOT NULL, balance_after INTEGER);
        CREATE UNIQUE INDEX IF NOT EXISTS txns_ref ON txns(account_id, ref, is_credit) WHERE ref IS NOT NULL;
        CREATE INDEX IF NOT EXISTS txns_time ON txns(occurred_at);
        CREATE TABLE IF NOT EXISTS payees(key TEXT PRIMARY KEY, name TEXT NOT NULL);
        """

    // payees becomes the rename + category map: one row per UPI ID or merchant, applied to every
    // past and future payment. A txn's own title/category_id override it for that payment only.
    private static let v2 = """
        ALTER TABLE raw_messages ADD COLUMN seen_count INTEGER NOT NULL DEFAULT 1;
        ALTER TABLE raw_messages ADD COLUMN sender TEXT;
        ALTER TABLE accounts ADD COLUMN merged_into INTEGER;
        ALTER TABLE txns ADD COLUMN payee_key TEXT;
        ALTER TABLE txns ADD COLUMN category_id INTEGER;
        ALTER TABLE txns ADD COLUMN kind TEXT NOT NULL DEFAULT 'normal';
        ALTER TABLE txns ADD COLUMN debt INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE txns ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE txns ADD COLUMN note TEXT;
        ALTER TABLE txns ADD COLUMN title TEXT;
        ALTER TABLE txns ADD COLUMN dup_of INTEGER;
        ALTER TABLE txns ADD COLUMN mandate_id INTEGER;
        CREATE INDEX txns_payee ON txns(payee_key);
        CREATE INDEX txns_account_time ON txns(account_id, occurred_at);
        CREATE INDEX txns_mandate ON txns(mandate_id) WHERE mandate_id IS NOT NULL;
        CREATE TABLE payees_v2(key TEXT PRIMARY KEY, name TEXT, category_id INTEGER);
        INSERT INTO payees_v2(key, name) SELECT key, name FROM payees;
        DROP TABLE payees;
        ALTER TABLE payees_v2 RENAME TO payees;
        CREATE TABLE categories(
            id INTEGER PRIMARY KEY, name TEXT NOT NULL, icon TEXT NOT NULL, color INTEGER NOT NULL,
            budget INTEGER, sort INTEGER NOT NULL DEFAULT 0);
        INSERT INTO categories(id, name, icon, color, sort) VALUES
            (1, 'Food', 'fork.knife', 0xFB923C, 1),
            (2, 'Groceries', 'cart', 0xA3E635, 2),
            (3, 'Shopping', 'bag', 0xE879F9, 3),
            (4, 'Transport', 'car', 0x38BDF8, 4),
            (5, 'Bills', 'bolt', 0xFACC15, 5),
            (6, 'Rent', 'house', 0x818CF8, 6),
            (7, 'Subscriptions', 'repeat', 0xA78BFA, 7),
            (8, 'Entertainment', 'film', 0xF472B6, 8),
            (9, 'Health', 'cross.case', 0xFB7185, 9),
            (10, 'Travel', 'airplane', 0x22D3EE, 10),
            (11, 'Education', 'book', 0x2DD4BF, 11),
            (12, 'Family', 'person.2', 0xFBBF24, 12),
            (13, 'Investments', 'chart.line.uptrend.xyaxis', 0x34D399, 13),
            (14, 'Cash', 'banknote', 0x94A3B8, 14),
            (15, 'Salary', 'briefcase', 0x34D399, 15),
            (16, 'Other', 'square.grid.2x2', 0xA3A3A3, 16);
        CREATE TABLE mandates(
            id INTEGER PRIMARY KEY, key TEXT NOT NULL UNIQUE, name TEXT NOT NULL, name_key TEXT NOT NULL,
            amount INTEGER, frequency TEXT, account_id INTEGER, status TEXT NOT NULL, status_at REAL NOT NULL,
            last_debit_at REAL, next_due_at REAL);
        CREATE INDEX mandates_name ON mandates(name_key);
        CREATE TABLE plans(
            id INTEGER PRIMARY KEY, title TEXT NOT NULL, payee_key TEXT, amount INTEGER NOT NULL,
            day INTEGER NOT NULL, category_id INTEGER, paid_month INTEGER, active INTEGER NOT NULL DEFAULT 1);
        """

    // Nested categories, per-amount payee rules, and bill splits.
    // rules: one row per (payee, amount), e.g. AIRTEL at ₹299 -> "Mom's recharge" in Bills › Mobile recharge.
    // txns.shared_out: the part of a bill friends owe you, so spending counts only your share.
    // split_shares.they_owe: 1 when they pay you back, 0 when you pay them; settled_txn links the payment that settled it.
    private static let v4 = """
        ALTER TABLE categories ADD COLUMN parent_id INTEGER;
        ALTER TABLE txns ADD COLUMN shared_out INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE txns ADD COLUMN share_id INTEGER;
        CREATE INDEX categories_parent ON categories(parent_id);
        INSERT OR IGNORE INTO categories(id, name, icon, color, sort, parent_id) VALUES
            (101, 'Mobile recharge', 'iphone', 0xFACC15, 1, 5),
            (102, 'Electricity', 'lightbulb', 0xFACC15, 2, 5),
            (103, 'Internet & TV', 'wifi', 0xFACC15, 3, 5);
        CREATE TABLE rules(
            id INTEGER PRIMARY KEY, payee_key TEXT NOT NULL, amount INTEGER NOT NULL,
            category_id INTEGER, title TEXT, UNIQUE(payee_key, amount));
        CREATE TABLE splits(
            id INTEGER PRIMARY KEY, txn_id INTEGER, title TEXT NOT NULL, total INTEGER NOT NULL,
            category_id INTEGER, created_at REAL NOT NULL);
        CREATE TABLE split_shares(
            id INTEGER PRIMARY KEY, split_id INTEGER NOT NULL REFERENCES splits(id) ON DELETE CASCADE,
            name TEXT NOT NULL, phone TEXT, vpa TEXT, amount INTEGER NOT NULL, they_owe INTEGER NOT NULL DEFAULT 1,
            settled_txn INTEGER, settled_at REAL);
        CREATE INDEX shares_open ON split_shares(amount) WHERE settled_at IS NULL;
        PRAGMA user_version = 4;
        """

    // Solid, consistent category icons (the outline ones read thin on dark). A category whose icon you changed
    // keeps your choice: each update only touches the icon it was seeded with.
    private static let v5 = """
        UPDATE categories SET icon = 'basket.fill' WHERE id = 2 AND icon = 'cart';
        UPDATE categories SET icon = 'bag.fill' WHERE id = 3 AND icon = 'bag';
        UPDATE categories SET icon = 'car.fill' WHERE id = 4 AND icon = 'car';
        UPDATE categories SET icon = 'receipt.fill' WHERE id = 5 AND icon = 'bolt';
        UPDATE categories SET icon = 'house.fill' WHERE id = 6 AND icon = 'house';
        UPDATE categories SET icon = 'play.rectangle.fill' WHERE id = 7 AND icon IN ('tv', 'repeat');
        UPDATE categories SET icon = 'popcorn.fill' WHERE id = 8 AND icon = 'film';
        UPDATE categories SET icon = 'cross.case.fill' WHERE id = 9 AND icon = 'cross.case';
        UPDATE categories SET icon = 'graduationcap.fill' WHERE id = 11 AND icon = 'book';
        UPDATE categories SET icon = 'figure.2.and.child.holdinghands' WHERE id = 12 AND icon = 'person.2';
        UPDATE categories SET icon = 'banknote.fill' WHERE id = 14 AND icon = 'banknote';
        UPDATE categories SET icon = 'briefcase.fill' WHERE id = 15 AND icon = 'briefcase';
        UPDATE categories SET icon = 'square.grid.2x2.fill' WHERE id = 16 AND icon = 'square.grid.2x2';
        UPDATE categories SET icon = 'simcard.fill' WHERE id = 101 AND icon = 'iphone';
        UPDATE categories SET icon = 'bolt.fill' WHERE id = 102 AND icon = 'lightbulb';
        PRAGMA user_version = 5;
        """

    // Line symbols in the style of fork.knife (clear outlines read better small than filled shapes). Again only
    // the seeded icons change.
    private static let v6 = """
        UPDATE categories SET icon = 'carrot' WHERE id = 2 AND icon IN ('basket.fill', 'cart');
        UPDATE categories SET icon = 'bag' WHERE id = 3 AND icon IN ('bag.fill', 'bag');
        UPDATE categories SET icon = 'car' WHERE id = 4 AND icon IN ('car.fill', 'car');
        UPDATE categories SET icon = 'receipt' WHERE id = 5 AND icon IN ('receipt.fill', 'bolt');
        UPDATE categories SET icon = 'house' WHERE id = 6 AND icon IN ('house.fill', 'house');
        UPDATE categories SET icon = 'play.square.stack' WHERE id = 7 AND icon IN ('play.rectangle.fill', 'tv', 'repeat');
        UPDATE categories SET icon = 'popcorn' WHERE id = 8 AND icon IN ('popcorn.fill', 'film');
        UPDATE categories SET icon = 'stethoscope' WHERE id = 9 AND icon IN ('cross.case.fill', 'cross.case');
        UPDATE categories SET icon = 'graduationcap' WHERE id = 11 AND icon IN ('graduationcap.fill', 'book');
        UPDATE categories SET icon = 'figure.and.child.holdinghands' WHERE id = 12 AND icon IN ('figure.2.and.child.holdinghands', 'person.2');
        UPDATE categories SET icon = 'banknote' WHERE id = 14 AND icon IN ('banknote.fill', 'banknote');
        UPDATE categories SET icon = 'briefcase' WHERE id = 15 AND icon IN ('briefcase.fill', 'briefcase');
        UPDATE categories SET icon = 'square.grid.2x2' WHERE id = 16 AND icon IN ('square.grid.2x2.fill', 'square.grid.2x2');
        UPDATE categories SET icon = 'simcard' WHERE id = 101 AND icon IN ('simcard.fill', 'iphone');
        UPDATE categories SET icon = 'bolt' WHERE id = 102 AND icon IN ('bolt.fill', 'lightbulb');
        PRAGMA user_version = 6;
        """

    // Income you enter yourself. income_plan: "from this month on" (start is yyyymm); income_month: one month only.
    private static let v7 = """
        CREATE TABLE income_plan(id INTEGER PRIMARY KEY, start INTEGER NOT NULL UNIQUE, amount INTEGER NOT NULL, note TEXT);
        CREATE TABLE income_month(month INTEGER PRIMARY KEY, amount INTEGER NOT NULL, note TEXT);
        PRAGMA user_version = 7;
        """

    // Several incomes, each with gross pay and tax deducted; one-month changes per source; one-off extras.
    // account_secrets: bank details sealed with the Keychain key (see Vault). v7 data moves into a "Salary" source.
    private static let v8 = """
        CREATE TABLE income_sources(id INTEGER PRIMARY KEY, name TEXT NOT NULL, salary INTEGER NOT NULL DEFAULT 0, account_id INTEGER);
        CREATE TABLE income_rates(
            source_id INTEGER NOT NULL, start INTEGER NOT NULL, gross INTEGER NOT NULL, tax INTEGER NOT NULL DEFAULT 0, note TEXT,
            PRIMARY KEY(source_id, start));
        CREATE TABLE income_overrides(
            source_id INTEGER NOT NULL, month INTEGER NOT NULL, gross INTEGER, tax INTEGER, note TEXT, PRIMARY KEY(source_id, month));
        CREATE TABLE income_extras(id INTEGER PRIMARY KEY, month INTEGER NOT NULL, title TEXT NOT NULL, gross INTEGER NOT NULL, tax INTEGER NOT NULL DEFAULT 0);
        INSERT INTO income_sources(id, name, salary)
            SELECT 1, 'Salary', 1 WHERE EXISTS (SELECT 1 FROM income_plan) OR EXISTS (SELECT 1 FROM income_month);
        INSERT INTO income_rates(source_id, start, gross, note) SELECT 1, start, amount, note FROM income_plan;
        INSERT INTO income_overrides(source_id, month, gross, note) SELECT 1, month, amount, note FROM income_month;
        DROP TABLE income_plan;
        DROP TABLE income_month;
        CREATE TABLE account_secrets(account_id INTEGER PRIMARY KEY, sealed TEXT NOT NULL);
        PRAGMA user_version = 8;
        """

    // accounts.disabled: shown but closed. txns.needs_review: imported payments the rules could not label;
    // the partial index makes the Review list and count cheap at any size.
    private static let v9 = """
        ALTER TABLE accounts ADD COLUMN disabled INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE txns ADD COLUMN needs_review INTEGER NOT NULL DEFAULT 0;
        CREATE INDEX txns_review ON txns(payee_key) WHERE needs_review = 1;
        PRAGMA user_version = 9;
        """

    // raw_messages.parser_version: which parser last read the message, so failures can be re-read after a
    // parser fix, and the parser log export says which version gave up.
    private static let v10 = """
        ALTER TABLE raw_messages ADD COLUMN parser_version INTEGER NOT NULL DEFAULT 0;
        CREATE INDEX raw_status ON raw_messages(status, parser_version);
        PRAGMA user_version = 10;
        """

    // Payments that already have a category through a payee or rule never needed Review.
    private static let v11 = """
        UPDATE txns SET needs_review = 0 WHERE needs_review = 1 AND id IN (
            SELECT t.id FROM txns t \(joinsSQL) WHERE t.needs_review = 1 AND \(categorySQL) IS NOT NULL);
        PRAGMA user_version = 11;
        """

    // People in your iPhone contacts get this category instead of none (ContactNames.matchAll).
    private static let v12 = """
        INSERT OR IGNORE INTO categories(id, name, icon, color, sort) VALUES
            (\(Database.contactsCategory), 'Contacts', 'person', 0x60A5FA, 17);
        PRAGMA user_version = 12;
        """

    // Smaller on disk, no table scans on reload. raw_messages loses UNIQUE(body), whose index was a second copy
    // of every SMS; an 8-byte hash of the text is indexed instead (see insertRaw). The two partial indexes hold
    // only the handful of rows the Review count looks for, so counting them never scans the tables.
    private static let v13 = """
        CREATE TABLE raw_messages_v2(
            id INTEGER PRIMARY KEY, body TEXT NOT NULL, body_hash INTEGER NOT NULL DEFAULT 0, source TEXT NOT NULL,
            received_at REAL NOT NULL, status TEXT NOT NULL, note TEXT, seen_count INTEGER NOT NULL DEFAULT 1, sender TEXT,
            parser_version INTEGER NOT NULL DEFAULT 0);
        INSERT INTO raw_messages_v2(id, body, source, received_at, status, note, seen_count, sender, parser_version)
            SELECT id, body, source, received_at, status, note, seen_count, sender, parser_version FROM raw_messages;
        DROP TABLE raw_messages;
        ALTER TABLE raw_messages_v2 RENAME TO raw_messages;
        CREATE INDEX raw_status ON raw_messages(status, parser_version);
        CREATE INDEX raw_repeat ON raw_messages(id) WHERE seen_count > 1;
        CREATE INDEX txns_dup ON txns(id) WHERE dup_of IS NOT NULL;
        """
}
