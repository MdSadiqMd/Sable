#!/usr/bin/env python3
"""Turn PhonePe and Google Pay statements into a Sable seed file.

    python3 Seed/build_seed.py --phonepe PhonePe_Transaction_Statement.csv --gpay gpay_statement.pdf
    python3 Seed/build_seed.py --selftest

Writes Seed/out/sable-seed.json (git-ignored: it's your money). Import it in Sable under
Settings > Your data > Import a seed file. Importing twice is harmless: payments are matched by UPI reference.

Labelling is deterministic: ordered keyword rules per payee name, first match wins. A payee no rule
understands is left without a category and marked for Review, where one choice labels all of its payments.
The GPay PDF is read with `pdftotext -layout` (poppler); run under `nix shell nixpkgs#poppler-utils`.
"""
import argparse
import csv
import json
import re
import subprocess
import sys
from collections import Counter, defaultdict
from datetime import datetime
from decimal import Decimal
from pathlib import Path

# Your accounts, by the last digits the statements use. GPay names 8222 as Canara Bank; 5850 is the
# 14-digit HDFC account, now disabled but kept so its history shows.
ACCOUNTS = {
    "8222": {"bank": "Canara", "last4": "8222", "disabled": False},
    "5850": {"bank": "HDFC", "last4": "5850", "disabled": True},
}

# Categories the seed may create; the rest already ship with Sable. Paths use " › " between levels.
NEW_CATEGORIES = {
    "Education › Printing & stationery": {"icon": "printer", "color": 0x2DD4BF},
    "Personal use": {"icon": "person.crop.circle", "color": 0xA78BFA},
}

# (pattern on the payee name, category path). First match wins, so specific rules sit above broad ones.
RULES = [
    (r"hire science", "Salary"),
    (r"zerodha|groww|upstox|angel one|kuvera|\bcoin by\b|mutual fund|\bsip\b", "Investments"),
    (r"nobroker|stanza ?living|dtwelve|\bco-?living\b|\bhostel\b|\bpg\b|zolo", "Rent"),
    (r"aliste|electricity|bescom|apspdcl|tsspdcl|power distribution", "Bills › Electricity"),
    (r"spectra|act fibernet|hathway|jio ?fiber|airtel xstream|broadband|high speed internet|^dth$|tata ?play|dish ?tv", "Bills › Internet & TV"),
    (r"^mobile recharge$|^airtel$|^bharti airtel|^jio$|vodafone|\bvi\b|bsnl|prepaid recharge", "Bills › Mobile recharge"),
    (r"airtel payments bank", "Bills"),
    (r"redbus|irctc|makemytrip|goibibo|ixigo|abhibus|indigo|air india|cleartrip|yatra|transport corporation", "Travel"),
    (r"rapido|roppen|\buber\b|\bola\b|namma yatri|metro|bmtc|apsrtc|tsrtc|ksrtc|fastag|petrol|fuel|hpcl|bpcl|indian ?oil|parking", "Commute"),
    (r"xerox|copier|stationery|stationary|photo studio|printers?\b|printing", "Education › Printing & stationery"),
    (r"institute|academy|college|university|school|coaching|udemy|coursera|exam fee|physicswallah|\biit\b|book ?store|books\b", "Education"),
    (r"pharma|pharmacy|medicals?\b|medical store|hospital|clinic|diagnostic|apollo|medlife|1mg|netmeds|dental|doctor", "Health"),
    (r"hair|salon|saloon|beauty|parlou?r|barber|grooming|\bspa\b|dry clean|laundry", "Personal use"),
    (r"pvr|inox|cinepolis|bookmyshow|bigtree entertainment|district movie|cinema|theatre|multiplex", "Entertainment"),
    (r"\baws\b|google cloud|google play|youtube|spotify|netflix|prime video|github|openai|notion|microsoft|apple\.com", "Subscriptions"),
    (r"restaurant|\bcafe\b|kafe|\bchai\b|\btea\b|\bmess\b|kitchen|tiffin|biriyani|biryani|bakery|bakers|pizza|\bfoods?\b|"
     r"hospitality|zomato|swiggy|domino|pani ?puri|sweet|juice|cool bar|\bhotel\b|dhaba|canteen|eatery|burger|kfc|mcdonald|"
     r"oo?ttupura|rameshwaram|chaa?t\b|ice ?cream|creamery|haldiram|darshini|bawarchi|flavours|starbucks|shawarma|roll shop|"
     r"chana shop|curry point|bake point|lickees", "Food"),
    (r"fruit|vegetable|kirana|gen[ae]ral stores?|super ?market|shopping mart|\bas mart\b|tr[ae]ders\b|chiken|bazaar|bazar|provision|grocer|dmart|blinkit|zepto|bigbasket|instamart|"
     r"jiomart|flour|floor mill|chicken|mutton|meat|\bfish\b|\bmilk\b|\bpalu\b|dairy", "Groceries"),
    (r"amazon|flipkart|myntra|ajio|meesho|nykaa|mega mart|case of base|fancy|electricals?|electronics|mobiles\b|footwear|"
     r"textiles|garments|lenskart|decathlon|croma|reliance digital|novelties|gifts?\b|shoe|lifestyle|bangle|computers|it store", "Shopping"),
]
RULES = [(re.compile(p, re.I), c) for p, c in RULES]
OWN = re.compile(r"^(bank account )?x+(8222|5850)$", re.I)


def classify(name, credit):
    """(category path or None, kind, needs review, why). Kind is normal, transfer or refund."""
    if OWN.match(name):
        return None, "transfer", False, "Between your accounts"
    for pattern, category in RULES:
        if pattern.search(name):
            # Money back from a shop is a refund in that shop's category; pay and investment returns are income.
            refund = credit and category not in ("Salary", "Investments")
            return category, "refund" if refund else "normal", False, ""
    if re.match(r"^bank account", name, re.I):
        return None, "normal", True, "Transfer to a bank account"
    if credit:
        return None, "normal", True, "Money received"
    return None, "normal", True, "Not sure what this is"


def paise(text):
    """Exact: decimal arithmetic, never floats. Refuses anything finer than a paisa rather than rounding it."""
    value = Decimal(text.replace(",", "").replace("₹", "").strip()) * 100
    if value != value.to_integral_value():
        raise ValueError(f"Amount finer than a paisa: {text}")
    return int(value)


def payee_of(details):
    return re.sub(r"^(Paid to|Received from|Paid -|Bill paid -)\s*", "", details).strip()


def read_phonepe(path):
    lines = Path(path).read_text(encoding="utf-8-sig").splitlines()
    header = next(i for i, line in enumerate(lines) if line.startswith("Date,Time"))
    out = []
    for r in csv.DictReader(lines[header:]):
        if r.get("Transaction Type") not in ("Debit", "Credit"):
            continue  # the footer's terms and links
        instrument = (r["Credit/debit instrument"] or "")[-4:]
        account = instrument if instrument in ACCOUNTS else "8222"  # one row says only "Account"; it landed in 8222
        when = datetime.strptime(f"{r['Date']} {r['Time'].strip()}", "%Y-%m-%d %H:%M")
        out.append({
            "date": when.strftime("%Y-%m-%dT%H:%M:00+05:30"),
            "amount": paise(r["Amount"]),
            "credit": r["Transaction Type"] == "Credit",
            "name": payee_of(r["Transaction Details"]),
            "ref": (r["UTR"] or r["Transaction ID"]).strip(),
            "account": account,
            "app": "PhonePe",
        })
    return out


GPAY_ROW = re.compile(
    r"^(\d{2} \w{3}, \d{4})\s+(Paid to|Received from)\s+(.+?)\s+₹([\d,]+(?:\.\d+)?)\s*$\n"
    r"^(\d{1,2}:\d{2} [AP]M)\s+UPI Transaction ID:\s*(\d+)\s*$\n"
    r"^\s*Paid (?:by|to) .*?(\d{4})\s*$",
    re.M,
)


def read_gpay(path):
    text = subprocess.run(["pdftotext", "-layout", str(path), "-"], capture_output=True, text=True, check=True).stdout
    out = []
    for day, direction, name, amount, time, ref, last4 in GPAY_ROW.findall(text):
        when = datetime.strptime(f"{day} {time}", "%d %b, %Y %I:%M %p")
        out.append({
            "date": when.strftime("%Y-%m-%dT%H:%M:00+05:30"),
            "amount": paise(amount),
            "credit": direction == "Received from",
            "name": name.strip(),
            "ref": ref,
            "account": last4 if last4 in ACCOUNTS else "8222",
            "app": "Google Pay",
        })
    return out, len(re.findall(r"UPI Transaction ID", text))


def build(rows):
    # The same payment in both apps (or twice in one file) keeps one copy.
    seen, unique = set(), []
    for row in rows:
        key = (row["ref"], row["credit"])
        if key in seen:
            continue
        seen.add(key)
        unique.append(row)
    payees = {}
    for row in unique:
        category, kind, review, why = classify(row["name"], row["credit"])
        row.update(kind=kind, review=review)
        # Payees are keyed the way Sable keys them (case-insensitive name), so one label covers every spelling.
        payee = payees.setdefault(row["name"].upper(), {"name": row["name"], "category": category, "why": why, "count": 0, "total": 0})
        payee["count"] += 1
        payee["total"] += row["amount"]
    return {
        "version": 1,
        "accounts": list(ACCOUNTS.values()),
        "categories": [{"path": p, **v} for p, v in NEW_CATEGORIES.items()],
        "payees": [{"name": p["name"], "category": p["category"]} for p in payees.values() if p["category"]],
        "transactions": sorted(unique, key=lambda r: r["date"]),
    }, payees


def report(seed, payees):
    txns = seed["transactions"]
    by_category = Counter()
    for t in txns:
        by_category[payees[t["name"].upper()]["category"] or ("(transfer)" if t["kind"] == "transfer" else "(review)")] += 1
    print(f"{len(txns)} payments, {len(payees)} payees")
    for category, count in by_category.most_common():
        print(f"  {count:5d}  {category}")
    review = sorted((p for p in payees.values() if not p["category"] and p["why"] != "Between your accounts"), key=lambda p: -p["total"])
    print(f"{len(review)} payees for Review; the biggest:")
    for p in review[:15]:
        print(f"  {p['count']:4d}  ₹{p['total'] / 100:>12,.0f}  {p['name']}  ({p['why']})")


def selftest():
    assert classify("XXXXXXXXXX5850", False)[:2] == (None, "transfer")
    assert classify("Bank Account XXXXXXXXXX5850", False)[1] == "transfer"
    assert classify("Bank Account XXXXXXX7594", False)[2] is True
    assert classify("Rameshwaram Cafe Rajajinagar", False)[0] == "Food"
    assert classify("Aliste Technologies Private Li", False)[0] == "Bills › Electricity"
    assert classify("M. S. COPIER CENTER", False)[0] == "Education › Printing & stationery"
    assert classify("KEMPEGOWDA FRUIT SHOP", False)[0] == "Groceries"
    assert classify("Google Cloud", True)[:2] == ("Subscriptions", "refund")
    assert classify("MOHAMEED IBRAHEEM", True)[2] is True
    assert classify("SRI VIJAYADURGA HAIR STYLE", False)[0] == "Personal use"
    assert classify("ROPPEN TRANSPORTATION SERVICES PRIVATE LIMITED", False)[0] == "Commute"
    assert classify("TELANGANA STATE ROAD TRANSPORT CORPORATION", False)[0] == "Travel"
    assert classify("Hire Science Inc", True)[:2] == ("Salary", "normal")
    assert classify("ZERODHA BROKING LTD", False)[0] == "Investments"
    assert paise("1,234.50") == 123450 and paise("₹407.33") == 40733
    assert paise("0.29") == 29 and paise("588.82") == 58882 and paise("1.1") == 110  # floats get some of these wrong
    seed, _ = build([
        {"date": "2026-01-01T10:00:00+05:30", "amount": 100, "credit": False, "name": "Rapido", "ref": "1", "account": "8222", "app": "PhonePe"},
        {"date": "2026-01-01T10:00:00+05:30", "amount": 100, "credit": False, "name": "Rapido", "ref": "1", "account": "8222", "app": "Google Pay"},
    ])
    assert len(seed["transactions"]) == 1, "same reference twice keeps one"
    print("selftest ok")


def main():
    args = argparse.ArgumentParser()
    args.add_argument("--phonepe")
    args.add_argument("--gpay")
    args.add_argument("--out", default=str(Path(__file__).parent / "out" / "sable-seed.json"))
    args.add_argument("--selftest", action="store_true")
    a = args.parse_args()
    if a.selftest:
        return selftest()
    rows = []
    if a.phonepe:
        phonepe = read_phonepe(a.phonepe)
        print(f"PhonePe: {len(phonepe)} rows")
        rows += phonepe
    if a.gpay:
        gpay, listed = read_gpay(a.gpay)
        print(f"Google Pay: {len(gpay)} rows read of {listed} listed")
        if len(gpay) != listed:
            sys.exit("Google Pay: some rows didn't match the expected layout; nothing written")
        rows += gpay
    seed, payees = build(rows)
    out = Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(seed, ensure_ascii=False, indent=1))
    report(seed, payees)
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
