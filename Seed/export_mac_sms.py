#!/usr/bin/env python3
"""Back-fill: export past bank SMS from the Mac's Messages database for Sable's "Import SMS from a text file".

iOS gives apps no access to SMS history, but a Mac signed in to the same Apple Account keeps a copy in
~/Library/Messages/chat.db when Messages in iCloud (or Text Message Forwarding) is on. The terminal running this
needs Full Disk Access (System Settings > Privacy & Security). The database is copied first and only read.

    python3 Seed/export_mac_sms.py                   # -> Seed/out/sms-history.txt
    python3 Seed/export_mac_sms.py --since 2024-04-01
    python3 Seed/export_mac_sms.py --selftest

Output: one message per block, blank line between, each headed `#sms <time> <sender>` so the app keeps the
real arrival time and applies its sender check. Only business senders (letters, e.g. AX-CANBNK-S) whose text
looks like money are kept; personal chats are never read into the file.
"""

import argparse
import datetime as dt
import pathlib
import re
import shutil
import sqlite3
import sys
import tempfile

CHAT_DB = pathlib.Path.home() / "Library/Messages/chat.db"
APPLE_EPOCH = dt.datetime(2001, 1, 1, tzinfo=dt.timezone.utc)
MONEY_HINT = re.compile(r"(?i)(\brs\.?|\binr\b|₹|debited|credited|\ba/c\b|\bacct\b|\bupi\b|mandate|autopay|balance|\bspent\b)")
PHONE = re.compile(r"^\+?\d[\d\s-]*$|@")


def decode_attributed_body(blob):
    """Plain text from an NSAttributedString typedstream (newer macOS leaves `text` NULL and stores this).
    Layout after the class name: 5 bytes of type info, then a length (one byte, or 0x81 + uint16 LE,
    or 0x82 + uint32 LE), then UTF-8 bytes."""
    if not blob:
        return None
    i = blob.find(b"NSString")
    if i < 0:
        return None
    i += len(b"NSString") + 5
    if i >= len(blob):
        return None
    n = blob[i]
    i += 1
    if n == 0x81:
        n, i = int.from_bytes(blob[i : i + 2], "little"), i + 2
    elif n == 0x82:
        n, i = int.from_bytes(blob[i : i + 4], "little"), i + 4
    return blob[i : i + n].decode("utf-8", "replace")


def apple_time(value):
    # Since High Sierra `date` is nanoseconds since 2001; older rows are seconds.
    seconds = value / 1e9 if value > 1e11 else value
    return APPLE_EPOCH + dt.timedelta(seconds=seconds)


def messages(db_path, since=None):
    con = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    rows = con.execute(
        """SELECT m.date, h.id, m.text, m.attributedBody FROM message m JOIN handle h ON h.ROWID = m.handle_id
           WHERE m.is_from_me = 0 AND COALESCE(m.service, 'SMS') IN ('SMS', 'RCS') ORDER BY m.date"""
    )
    for date, sender, text, body_blob in rows:
        if not sender or PHONE.search(sender):
            continue
        body = text if text else decode_attributed_body(body_blob)
        if not body or not MONEY_HINT.search(body):
            continue
        at = apple_time(date)
        if since and at < since:
            continue
        # A blank line inside a message would split it in two on import.
        body = re.sub(r"\n\s*\n", "\n", body.replace("\r\n", "\n")).strip()
        yield at, sender.strip(), body
    con.close()


def export(source, out, since=None):
    with tempfile.TemporaryDirectory() as tmp:
        copy = pathlib.Path(tmp) / "chat.db"
        for suffix in ("", "-wal", "-shm"):
            if pathlib.Path(str(source) + suffix).exists():
                shutil.copyfile(str(source) + suffix, str(copy) + suffix)
        found = list(messages(copy, since))
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(
        "\n\n".join(f"#sms {at.astimezone().isoformat(timespec='seconds')} {sender}\n{body}" for at, sender, body in found)
        + "\n"
    )
    return len(found)


def selftest():
    def blob(s):
        b = s.encode()
        n = bytes([len(b)]) if len(b) < 0x81 else b"\x81" + len(b).to_bytes(2, "little")
        return b"\x04\x0bstreamtyped\x81\xe8\x03\x84\x01@\x84\x84\x84\x12NSAttributedString\x00\x84\x84\x08NSObject\x00\x85\x92\x84\x84\x84\x08NSString\x01\x94\x84\x01+" + n + b + b"\x86\x84"

    long_sms = "Rs.1,250.00 debited from A/c XX7319 on 03-10-26 " + "x" * 200
    assert decode_attributed_body(blob("hello Rs 5")) == "hello Rs 5"
    assert decode_attributed_body(blob(long_sms)) == long_sms
    assert decode_attributed_body(None) is None

    with tempfile.TemporaryDirectory() as tmp:
        db = pathlib.Path(tmp) / "chat.db"
        con = sqlite3.connect(db)
        con.executescript(
            "CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT);"
            "CREATE TABLE message (ROWID INTEGER PRIMARY KEY, date INTEGER, handle_id INTEGER, is_from_me INTEGER,"
            " service TEXT, text TEXT, attributedBody BLOB);"
            "INSERT INTO handle VALUES (1, 'AX-CANBNK-S'), (2, '+919999999999'), (3, 'VM-HDFCBK'), (4, 'friend@icloud.com');"
        )
        t = int((dt.datetime(2026, 10, 3, 7, 4, tzinfo=dt.timezone.utc) - APPLE_EPOCH).total_seconds() * 1e9)
        rows = [
            (t, 1, 0, "SMS", "Rs.250 debited from A/c XX7319\n\nUPI ref 1", None),
            (t + 1, 3, 0, "SMS", None, blob(long_sms)),
            (t + 2, 2, 0, "SMS", "Rs 500 sent to you", None),  # personal number
            (t + 3, 4, 0, "iMessage", "Rs 500", None),  # iMessage chat
            (t + 4, 1, 0, "SMS", "Your OTP is 123456", None),  # no money hint
            (t + 5, 1, 1, "SMS", "Rs 1 debited", None),  # sent by me
            (t - 400 * 86400 * 10**9, 1, 0, "SMS", "Rs 9 debited", None),  # before --since
        ]
        con.executemany("INSERT INTO message (date, handle_id, is_from_me, service, text, attributedBody) VALUES (?,?,?,?,?,?)", rows)
        con.commit()
        con.close()
        out = pathlib.Path(tmp) / "out.txt"
        since = dt.datetime(2026, 1, 1, tzinfo=dt.timezone.utc)
        assert export(db, out, since) == 2
        blocks = out.read_text().strip().split("\n\n")
        assert len(blocks) == 2, blocks
        header, body = blocks[0].split("\n", 1)
        assert header.startswith("#sms 2026-10-03T") and header.endswith(" AX-CANBNK-S"), header
        assert dt.datetime.fromisoformat(header.split()[1]) == dt.datetime(2026, 10, 3, 7, 4, tzinfo=dt.timezone.utc)
        assert body == "Rs.250 debited from A/c XX7319\nUPI ref 1"
        assert blocks[1].endswith(long_sms) and " VM-HDFCBK\n" in blocks[1]
    print("selftest ok")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", type=pathlib.Path, default=CHAT_DB)
    ap.add_argument("--out", type=pathlib.Path, default=pathlib.Path(__file__).parent / "out/sms-history.txt")
    ap.add_argument("--since", type=dt.date.fromisoformat, help="YYYY-MM-DD, local time")
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest:
        selftest()
        sys.exit()
    since = dt.datetime.combine(a.since, dt.time()).astimezone() if a.since else None
    try:
        n = export(a.db, a.out, since)
    except (PermissionError, sqlite3.OperationalError) as e:
        sys.exit(f"Can't read {a.db}: {e}\nGive your terminal Full Disk Access (System Settings > Privacy & Security).")
    print(f"{n} bank SMS -> {a.out}\nAirDrop it to the iPhone, then Sable > Settings > Import SMS from a text file.")
