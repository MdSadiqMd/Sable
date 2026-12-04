import Foundation
import SQLite3

extension Database {
    /// A safety copy next to the database (replacing the last one of that name), taken before anything big.
    func saveCopy(named name: String) throws {
        let url = Self.fileURL.deletingLastPathComponent().appending(path: name)
        try? FileManager.default.removeItem(at: url)
        guard run("VACUUM INTO ?", url.path) else { throw DatabaseError("Couldn't save a copy of your data first") }
    }

    /// Clears payments and everything built from them: accounts, SMS, payee names and labels, rules, AutoPays,
    /// splits, bank details. Categories, monthly payments and income stay. Callers save a copy first.
    func clearMoneyData() {
        for table in ["split_shares", "splits", "rules", "payees", "mandates", "account_secrets", "txns", "raw_messages", "accounts"] {
            exec("DELETE FROM \(table)")
        }
    }

    /// A consistent single-file copy of everything, safe to take while the app is writing.
    func exportCopy() throws -> URL {
        let stamp = Date.now.formatted(.iso8601.year().month().day())
        let url = URL.temporaryDirectory.appending(path: "Sable-backup-\(stamp).sqlite")
        try? FileManager.default.removeItem(at: url)
        guard run("VACUUM INTO ?", url.path) else { throw DatabaseError("Couldn't write the backup") }
        return url
    }

    /// Replaces all data with a backup file. The current data is first saved next to the database
    /// (before-restore.sqlite), so a wrong file never loses anything.
    func restore(from url: URL) throws {
        var source: OpaquePointer?
        defer { sqlite3_close(source) }
        guard sqlite3_open_v2(url.path, &source, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw DatabaseError("That file isn't a backup")
        }
        func scalar(_ sql: String) -> String? {
            var st: OpaquePointer?
            defer { sqlite3_finalize(st) }
            guard sqlite3_prepare_v2(source, sql, -1, &st, nil) == SQLITE_OK, sqlite3_step(st) == SQLITE_ROW else { return nil }
            return sqlite3_column_text(st, 0).map { String(cString: $0) }
        }
        guard scalar("PRAGMA quick_check") == "ok",
            scalar("SELECT COUNT(*) FROM sqlite_master WHERE name IN ('txns','raw_messages','accounts')") == "3",
            let version = scalar("PRAGMA user_version").flatMap(Int.init), version <= 4
        else { throw DatabaseError("That file isn't a Sable backup, or it's from a newer version") }

        let safety = URL.applicationSupportDirectory.appending(path: "before-restore.sqlite")
        try? FileManager.default.removeItem(at: safety)
        guard run("VACUUM INTO ?", safety.path) else { throw DatabaseError("Couldn't save current data first") }

        guard let backup = sqlite3_backup_init(db, "main", source, "main") else {
            throw DatabaseError(String(cString: sqlite3_errmsg(db)))
        }
        sqlite3_backup_step(backup, -1)
        guard sqlite3_backup_finish(backup) == SQLITE_OK else { throw DatabaseError(String(cString: sqlite3_errmsg(db))) }
        migrate()
    }

}
