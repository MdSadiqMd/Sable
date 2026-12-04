#!/usr/bin/env python3
"""Check Sable's numbers against an independent recount, to the paisa, and time its main queries.

    python3 Seed/verify.py Seed/out/sable-seed.json path/to/sable.sqlite
    python3 Seed/verify.py Seed/out/sable-seed.json path/to/sable.sqlite --bench

The recount reads the seed file with plain Python (no SQL). The app side runs the exact SQL fragments from
Sable/Core/Database/Database+SQL.swift against a copy of the app's database, so a change to how Sable counts
spending shows up here. --bench grows a copy to ~100,000 payments and times the queries the screens run.
"""
import json
import os
import re
import shutil
import sqlite3
import sys
import tempfile
import time
from collections import defaultdict
from pathlib import Path

os.environ["TZ"] = "Asia/Kolkata"  # SQLite's 'localtime' follows the process zone; the phone is in India
time.tzset()
SWIFT = Path(__file__).resolve().parent.parent / "Sable/Core/Database/Database+SQL.swift"


def sql_fragments():
    """The app's own SQL: single-line and triple-quoted `static let` strings, with Swift interpolation resolved."""
    src = SWIFT.read_text()
    parts = {}
    for name, body in re.findall(r'static let (\w+) =\s*"(?!"")(.*?)"\n', src):
        parts[name] = body
    for name, value in re.findall(r'static let (\w+): Int64 = (\d+)', src):  # ids used inside SQL, e.g. debtCategory
        parts[name] = value
    for name, body in re.findall(r'static let (\w+) = """\n(.*?)"""', src, re.S):
        parts[name] = " ".join(body.split())
    for _ in range(3):  # \(nameSQL) inside other fragments
        for k, v in parts.items():
            parts[k] = re.sub(r"\\\((\w+)\)", lambda m: parts[m.group(1)], v)
    return parts


def key_of(name):
    """SMSParser.payeeKey for a name with no UPI ID."""
    return re.sub(r"[^A-Z0-9]+", " ", name.upper()).strip()


def recount(seed):
    """Spending the way Sable defines it: ordinary debits, minus refunds; transfers don't count."""
    category_of = {}
    for p in seed["payees"]:
        category_of.setdefault(key_of(p["name"]), p["category"])  # first label for a key wins, as on import
    months, days, categories = defaultdict(int), defaultdict(int), defaultdict(int)
    for t in seed["transactions"]:
        spend = t["amount"] if (not t["credit"] and t["kind"] == "normal") else -t["amount"] if t["kind"] == "refund" else 0
        if not spend:
            continue
        local = t["date"][:10]  # the seed's times are already Indian local time
        months[local[:7]] += spend
        days[local] += spend
        categories[category_of.get(key_of(t["name"])) or "(none)"] += spend
    return months, days, categories


def app_counts(db, sql):
    work = Path(tempfile.mkdtemp()) / "check.sqlite"  # the app's SQL may name columns newer than this file
    shutil.copy(db, work)
    con = sqlite3.connect(work)
    if "salary_month" not in {r[1] for r in con.execute("PRAGMA table_info(txns)")}:
        con.execute("ALTER TABLE txns ADD COLUMN salary_month INTEGER")
    if "hidden" not in {r[1] for r in con.execute("PRAGMA table_info(accounts)")}:
        con.execute("ALTER TABLE accounts ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0")
    where, spend, joins, category = sql["spendWhere"], sql["spendSQL"], sql["joinsSQL"], sql["categorySQL"]
    months = dict(con.execute(
        f"SELECT strftime('%Y-%m', t.occurred_at, 'unixepoch', 'localtime'), SUM({spend}) FROM txns t WHERE {where} GROUP BY 1"))
    days = dict(con.execute(
        f"SELECT date(t.occurred_at, 'unixepoch', 'localtime'), SUM({spend}) FROM txns t WHERE {where} GROUP BY 1"))
    paths = {}
    for cid, name, parent in con.execute("SELECT id, name, parent_id FROM categories"):
        paths[cid] = (name, parent)

    def path(cid):
        name, parent = paths[cid]
        return f"{path(parent)} › {name}" if parent else name

    categories = defaultdict(int)
    for cid, total in con.execute(f"SELECT {category}, SUM({spend}) FROM txns t {joins} WHERE {where} GROUP BY 1"):
        categories[path(cid) if cid else "(none)"] += total
    counts = con.execute("SELECT COUNT(*), SUM(kind = 'transfer'), SUM(needs_review) FROM txns").fetchone()
    con.close()
    return months, days, categories, counts


def compare(label, ours, theirs):
    keys = sorted(set(ours) | set(theirs))
    bad = [(k, ours.get(k, 0), theirs.get(k, 0)) for k in keys if ours.get(k, 0) != theirs.get(k, 0)]
    print(f"{label}: {len(keys)} compared, {len(bad)} different")
    for k, a, b in bad[:10]:
        print(f"   {k}: recount {a / 100:,.2f}  app {b / 100:,.2f}")
    return not bad


def epoch(day):
    """Local midnight as a Unix time, like Calendar.startOfDay on the phone."""
    return time.mktime(time.strptime(day, "%Y-%m-%d"))


def bench(db, sql):
    """Grow a copy to ~100k payments (the real ones repeated into earlier years) and time each screen's queries."""
    work = Path(tempfile.mkdtemp()) / "bench.sqlite"
    shutil.copy(db, work)
    con = sqlite3.connect(work)
    con.execute("PRAGMA journal_mode = WAL")
    cols = [r[1] for r in con.execute("PRAGMA table_info(txns)") if r[1] != "id"]
    base = con.execute("SELECT COUNT(*) FROM txns").fetchone()[0]
    copies = max(1, 100_000 // base)
    with con:
        for i in range(1, copies):
            shift = i * 400 * 86400  # each copy ~13 months earlier, so the real months stay as they are
            select = ", ".join(
                f"occurred_at - {shift}" if c == "occurred_at" else f"CASE WHEN ref IS NULL THEN NULL ELSE ref || '#{i}' END" if c == "ref" else c
                for c in cols)
            con.execute(f"INSERT INTO txns({', '.join(cols)}) SELECT {select} FROM txns WHERE ref NOT LIKE '%#%' OR ref IS NULL")
    total = con.execute("SELECT COUNT(*) FROM txns").fetchone()[0]
    with con:
        con.execute("UPDATE accounts SET balance = 1000000, balance_at = ? WHERE last4 = '8222'", (epoch("2026-10-01"),))
    con.execute("ANALYZE")
    size = os.path.getsize(work) + (os.path.getsize(f"{work}-wal") if os.path.exists(f"{work}-wal") else 0)
    print(f"Benchmark on {total:,} payments ({size / 1e6:.1f} MB):")
    month = (epoch("2026-10-01"), epoch("2026-11-01"))
    where, spend, joins, category = sql["spendWhere"], sql["spendSQL"], sql["joinsSQL"], sql["categorySQL"]
    between = "t.occurred_at >= ? AND t.occurred_at < ?"
    queries = {
        "Overview: spending by day (a month)": (
            f"SELECT date(t.occurred_at, 'unixepoch', 'localtime'), SUM({spend}) FROM txns t WHERE {where} AND {between} GROUP BY 1", month),
        "Overview: by category (a month)": (f"SELECT {category}, SUM({spend}) FROM txns t {joins} WHERE {where} AND {between} GROUP BY 1", month),
        "Categories: by category (a year)": (
            f"SELECT {category}, SUM({spend}) FROM txns t {joins} WHERE {where} AND {between} GROUP BY 1", (epoch("2025-11-01"), epoch("2026-11-01"))),
        "Activity: latest 200": (f"SELECT t.id, {sql['nameSQL']}, t.amount FROM txns t {joins} ORDER BY t.occurred_at DESC LIMIT 200", ()),
        "Accounts: balances (one with a balance set)": (
            "SELECT a.id, CASE WHEN a.balance IS NULL THEN NULL ELSE a.balance + COALESCE((SELECT SUM(CASE WHEN t.is_credit THEN t.amount "
            "ELSE -t.amount END) FROM txns t WHERE t.account_id = a.id AND t.occurred_at > a.balance_at AND t.kind != 'reversed'), 0) END "
            "FROM accounts a", ()),
        "Review: payees to label": (
            "SELECT g.payee_key, COALESCE(p.name, g.name), g.n, g.total FROM (SELECT payee_key, MAX(cp_name) AS name, COUNT(*) AS n, "
            "SUM(amount) AS total FROM txns WHERE needs_review = 1 AND payee_key IS NOT NULL GROUP BY payee_key) g "
            "LEFT JOIN payees p ON p.key = g.payee_key ORDER BY g.total DESC", ()),
        "Review: count (runs on every change)": ("SELECT COUNT(DISTINCT payee_key) FROM txns WHERE needs_review = 1", ()),
        "Payee page: one payee's payments": ("SELECT * FROM txns t WHERE t.payee_key = 'RAPIDO' ORDER BY t.occurred_at DESC", ()),
    }
    for label, (q, args) in queries.items():
        rows = len(con.execute(q, args).fetchall())  # also warms the cache, like a screen opened twice
        start = time.perf_counter()
        runs = 20
        for _ in range(runs):
            con.execute(q, args).fetchall()
        print(f"   {(time.perf_counter() - start) / runs * 1000:7.2f} ms  {label}  ({rows} rows)")
    con.close()
    shutil.rmtree(work.parent)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    seed = json.loads(Path(sys.argv[1]).read_text())
    work = Path(tempfile.mkdtemp()) / "sable.sqlite"
    con = sqlite3.connect(sys.argv[2])
    con.execute(f"VACUUM INTO '{work}'")  # a consistent copy; never touches the app's file
    con.close()
    sql = sql_fragments()
    months, days, categories = recount(seed)
    app_months, app_days, app_categories, (count, transfers, review) = app_counts(work, sql)
    ok = compare("Months", months, app_months) & compare("Days", days, app_days) & compare("Categories", categories, app_categories)
    expected = (len(seed["transactions"]), sum(t["kind"] == "transfer" for t in seed["transactions"]), sum(t["review"] for t in seed["transactions"]))
    print(f"Payments {count} (file {expected[0]}), transfers {transfers} ({expected[1]}), to review {review} ({expected[2]})")
    ok &= (count, transfers, review) == expected
    print("ALL MATCH" if ok else "MISMATCH")
    if "--bench" in sys.argv:
        bench(work, sql)
    shutil.rmtree(work.parent)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
