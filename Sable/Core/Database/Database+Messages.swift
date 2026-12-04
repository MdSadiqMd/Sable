import Foundation

extension Database {
    private static let iso = ISO8601DateFormatter()
    private static let code = Rx(#"\b\d{4,8}\b"#)

    enum RawInsert {
        case new(Int64)
        case duplicate(id: Int64, age: TimeInterval)
    }

    /// One row per distinct text. The lookup goes through the 8-byte hash index, then confirms on the text itself.
    func insertRaw(_ body: String, source: String, sender: String?, at: Date) -> RawInsert {
        let hash = body.stableHash
        if let (id, received) = query(
            "SELECT id, received_at FROM raw_messages WHERE body_hash = ? AND body = ?", hash, body, row: { ($0.int(0), $0.date(1)) }
        ).first {
            return .duplicate(id: id, age: at.timeIntervalSince(received))
        }
        run(
            "INSERT INTO raw_messages(body, body_hash, source, sender, received_at, status) VALUES(?,?,?,?,?,'review')", body, hash, source,
            sender, at)
        return .new(lastId)
    }

    func markSeenAgain(_ id: Int64) {
        run("UPDATE raw_messages SET seen_count = seen_count + 1 WHERE id = ?", id)
    }

    func setRawStatus(_ id: Int64, _ status: String, note: String?) {
        run("UPDATE raw_messages SET status = ?, note = ?, parser_version = ? WHERE id = ?", status, note, SMSParser.version, id)
    }

    func rawMessages(status: String) -> [RawRow] {
        query(
            "SELECT id, body, status, note, received_at, seen_count FROM raw_messages WHERE status = ? ORDER BY received_at DESC LIMIT 300",
            status
        ) {
            RawRow(id: $0.int(0), body: $0.text(1), status: $0.text(2), note: $0.textOrNil(3), at: $0.date(4), seenCount: Int($0.int(5)))
        }
    }

    func deleteRaw(_ id: Int64) { run("DELETE FROM raw_messages WHERE id = ?", id) }

    /// Messages a parser this old couldn't read: re-read after an update.
    func outdatedReview() -> [RawRow] {
        query(
            // Balance updates too: a new rule can turn one into a payment (Canara's "Dr. INR" read as a balance before v3).
            // And SMS dropped as repeats of a statement line before v4, which now join it as its text and balance.
            """
            SELECT id, body, status, note, received_at, seen_count, sender FROM raw_messages
            WHERE (status = 'review' OR note = 'Balance update' OR note LIKE 'Duplicate of ref%') AND parser_version < ?
            """,
            SMSParser.version
        ) {
            RawRow(
                id: $0.int(0), body: $0.text(1), status: $0.text(2), note: $0.textOrNil(3), at: $0.date(4), seenCount: Int($0.int(5)),
                sender: $0.textOrNil(6))
        }
    }

    /// Every message the parser didn't turn into a payment (couldn't read, or skipped), one JSON object per
    /// line, oldest first: the raw material for improving the rules. One-time codes are masked.
    func exportParserLog() throws -> URL {
        var lines: [String] = []
        for row in query(
            """
            SELECT received_at, sender, source, status, note, parser_version, seen_count, body
            FROM raw_messages WHERE status != 'parsed' ORDER BY received_at
            """,
            row: { r in
                (r.date(0), r.textOrNil(1), r.text(2), r.text(3), r.textOrNil(4), r.int(5), r.int(6), r.text(7))
            })
        {
            let (at, sender, source, status, reason, version, seen, body) = row
            let otp = (reason ?? "").localizedCaseInsensitiveContains("otp")
            let text = otp ? Self.code.replacing(body, with: "######") : body
            let object: [String: Any] = [
                "received_at": Self.iso.string(from: at), "sender": sender ?? NSNull(), "source": source, "status": status,
                "reason": reason ?? NSNull(), "parser_version": version, "seen_count": seen, "body": text,
            ]
            let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
            lines.append(String(decoding: data, as: UTF8.self))
        }
        let url = URL.temporaryDirectory.appending(path: "sable-parser-log.jsonl")
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

}
