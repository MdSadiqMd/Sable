import Foundation
import SQLite3
import os

/// One SQLite connection (SQLite ships with iOS). Money is integer paise; totals are computed in SQL
/// so only what's on screen is ever loaded into memory. Queries live in Database+Queries.swift.
final class Database {
    static let shared = Database()
    private(set) var db: OpaquePointer?

    static var fileURL: URL { URL.applicationSupportDirectory.appending(path: "sable.sqlite") }

    private init() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        guard sqlite3_open_v2(Self.fileURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK
        else {
            fatalError("Cannot open database: \(String(cString: sqlite3_errmsg(db)))")
        }
        // WAL with synchronous=FULL: every commit is flushed to storage before it returns, so a crash, a force
        // quit or the phone switching off never loses a saved payment.
        sqlite3_exec(db, "PRAGMA journal_mode = WAL; PRAGMA synchronous = FULL; PRAGMA foreign_keys = ON;", nil, nil, nil)
        migrate()
    }

    // MARK: Helpers

    /// Nestable: inner calls become savepoints. Rolls back if `body` throws.
    func transaction<T>(_ body: () throws -> T) rethrows -> T {
        exec("SAVEPOINT tx")
        do {
            let result = try body()
            exec("RELEASE tx")
            return result
        } catch {
            exec("ROLLBACK TO tx")
            exec("RELEASE tx")
            throw error
        }
    }

    /// On going to the background: refreshes the planner's statistics where they've gone stale, then folds the
    /// write-ahead log into the main file so the file on disk is complete on its own, for backups and for
    /// whatever happens to the app next.
    func checkpoint() { exec("PRAGMA optimize; PRAGMA wal_checkpoint(TRUNCATE)") }

    var changes: Int { Int(sqlite3_changes(db)) }
    var lastId: Int64 { sqlite3_last_insert_rowid(db) }

    private static let log = Logger(subsystem: "com.sadiq.sable", category: "db")

    func exec(_ sql: String) {
        if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK { fail(sql) }
    }

    /// Release builds keep going, so the failure is at least in the system log (Console, subsystem com.sadiq.sable).
    private func fail(_ sql: String) {
        let message = String(cString: sqlite3_errmsg(db))
        Self.log.error("SQLite: \(message, privacy: .public) in \(sql.prefix(200), privacy: .public)")
        assertionFailure("SQLite: \(message)")
    }

    @discardableResult
    func run(_ sql: String, _ args: Any?...) -> Bool {
        guard let st = prepare(sql, args) else { return false }
        defer { sqlite3_finalize(st) }
        let rc = sqlite3_step(st)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
            fail(sql)
            return false
        }
        return true
    }

    func query<T>(_ sql: String, _ args: Any?..., row: (Row) -> T) -> [T] {
        query(sql, args: args, row: row)
    }

    func query<T>(_ sql: String, args: [Any?], row: (Row) -> T) -> [T] {
        guard let st = prepare(sql, args) else { return [] }
        defer { sqlite3_finalize(st) }
        var out: [T] = []
        while sqlite3_step(st) == SQLITE_ROW { out.append(row(Row(st: st))) }
        return out
    }

    private func prepare(_ sql: String, _ args: [Any?]) -> OpaquePointer? {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else {
            fail(sql)
            return nil
        }
        for (i, arg) in args.enumerated() {
            let idx = Int32(i + 1)
            switch arg {
            case nil: sqlite3_bind_null(st, idx)
            case let v as Int64: sqlite3_bind_int64(st, idx, v)
            case let v as Int: sqlite3_bind_int64(st, idx, Int64(v))
            case let v as Bool: sqlite3_bind_int64(st, idx, v ? 1 : 0)
            case let v as Double: sqlite3_bind_double(st, idx, v)
            case let v as Date: sqlite3_bind_double(st, idx, v.timeIntervalSince1970)
            case let v as String: sqlite3_bind_text(st, idx, v, -1, sqliteTransient)
            default: assertionFailure("Unsupported SQLite argument: \(String(describing: arg))")
            }
        }
        return st
    }
}

struct DatabaseError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct Row {
    let st: OpaquePointer
    func int(_ i: Int32) -> Int64 { sqlite3_column_int64(st, i) }
    func intOrNil(_ i: Int32) -> Int64? { sqlite3_column_type(st, i) == SQLITE_NULL ? nil : int(i) }
    func bool(_ i: Int32) -> Bool { int(i) != 0 }
    func text(_ i: Int32) -> String { textOrNil(i) ?? "" }
    func textOrNil(_ i: Int32) -> String? { sqlite3_column_text(st, i).map { String(cString: $0) } }
    func date(_ i: Int32) -> Date { Date(timeIntervalSince1970: sqlite3_column_double(st, i)) }
    func dateOrNil(_ i: Int32) -> Date? { sqlite3_column_type(st, i) == SQLITE_NULL ? nil : date(i) }
}
