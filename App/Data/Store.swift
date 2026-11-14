import Foundation
import SQLite3

/// The answers of the API kept on the phone, in one SQLite file in Caches:
/// the raw body of each read by its path and query, and when it came. A read
/// younger than its path's `Freshness` is served from here without asking
/// the server; an older one is asked again, and kept here as the fallback for
/// a phone without network.
///
/// The server sends no ETag or Cache-Control for the API, so how long an
/// answer stays good is decided here (`Freshness.maxAge`), and a write the
/// server takes marks the answers it changes as old (`Freshness.touched`).
@MainActor
final class AnswerStore {
    struct Row {
        let body: Data
        let at: Date
    }

    /// Touched only on the main actor, and by `deinit` once nothing else can.
    nonisolated(unsafe) private var db: OpaquePointer?
    private let file: URL

    init(file: URL) {
        self.file = file
        open()
    }

    deinit { sqlite3_close(db) }

    func get(_ key: String) -> Row? {
        var row: Row?
        query("SELECT body, at FROM answers WHERE key = ?", [.text(key)]) { s in
            let n = Int(sqlite3_column_bytes(s, 0))
            let body = sqlite3_column_blob(s, 0).map { Data(bytes: $0, count: n) } ?? Data()
            row = Row(body: body, at: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)))
        }
        return row
    }

    func put(_ body: Data, key: String, path: String, at: Date = .now) {
        run("INSERT OR REPLACE INTO answers (key, path, body, at) VALUES (?, ?, ?, ?)",
            [.text(key), .text(path), .blob(body), .real(at.timeIntervalSince1970)])
    }

    /// Answers of these paths (and of the paths under them) become old: the
    /// next read asks the server, and they stay as the fallback until then.
    func stale(_ paths: [String]) {
        for p in paths {
            run("UPDATE answers SET at = 0 WHERE path = ? OR path LIKE ?", [.text(p), .text(p + "/%")])
        }
    }

    /// Every answer becomes old.
    func staleAll() { run("UPDATE answers SET at = 0", []) }

    /// Answers nobody read for a week: other days' screens.
    func prune(before: Date) {
        run("DELETE FROM answers WHERE seen < ?", [.real(before.timeIntervalSince1970)])
    }

    /// A read was served (from here or from the server): it stays out of `prune`.
    func seen(_ key: String, at: Date = .now) {
        run("UPDATE answers SET seen = ? WHERE key = ?", [.real(at.timeIntervalSince1970), .text(key)])
    }

    func clear() { run("DELETE FROM answers", []) }

    var count: Int {
        var n = 0
        query("SELECT COUNT(*) FROM answers", []) { n = Int(sqlite3_column_int64($0, 0)) }
        return n
    }

    // MARK: SQLite

    private func open() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
            // A broken file is only a cache: start it again.
            sqlite3_close(db)
            db = nil
            try? FileManager.default.removeItem(at: file)
            if sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) != SQLITE_OK { db = nil }
            return create()
        }
        create()
    }

    private func create() {
        run("PRAGMA journal_mode = WAL", [])
        run("""
            CREATE TABLE IF NOT EXISTS answers (
                key TEXT PRIMARY KEY,
                path TEXT NOT NULL,
                body BLOB NOT NULL,
                at REAL NOT NULL,
                seen REAL NOT NULL DEFAULT (strftime('%s','now'))
            )
            """, [])
        run("CREATE INDEX IF NOT EXISTS answers_path ON answers (path)", [])
    }

    private enum Value {
        case text(String), blob(Data), real(Double)
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func run(_ sql: String, _ values: [Value]) {
        query(sql, values) { _ in }
    }

    private func query(_ sql: String, _ values: [Value], row: (OpaquePointer) -> Void) {
        guard let db else { return }
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { return }
        defer { sqlite3_finalize(s) }
        for (i, v) in values.enumerated() {
            let at = Int32(i + 1)
            switch v {
            case let .text(t): sqlite3_bind_text(s, at, t, -1, Self.transient)
            case let .blob(d):
                _ = d.withUnsafeBytes { sqlite3_bind_blob(s, at, $0.baseAddress, Int32(d.count), Self.transient) }
            case let .real(r): sqlite3_bind_double(s, at, r)
            }
        }
        while sqlite3_step(s) == SQLITE_ROW { row(s) }
    }
}

/// How long an answer of the API stays good on the phone, and which answers
/// a write changes. The values are the app's choice, not the server's.
enum Freshness {
    /// Seconds an answer of `path` is served without asking the server.
    nonisolated static func maxAge(_ path: String) -> TimeInterval {
        switch path {
        case "now/weather": 30 * 60
        // Lists that change when edited on the site.
        case "food/recent", "food/items", "money/categories", "money/accounts", "money/currencies", "money/rates",
             "workout/routines", "workout/exercises": 60 * 60
        // The band syncs now and then, not every minute.
        case _ where path.hasPrefix("fitness/") && path != "fitness/measurements": 15 * 60
        case "workout/readiness": 15 * 60
        case "workout/sessions": 10 * 60
        // The day: the phone's own writes mark it old at once, so this only
        // bounds how late an edit made on the site shows here.
        default: 2 * 60
        }
    }

    /// The paths whose answers a taken write to `path` changes. Nil: it can
    /// change anything (Ani's actions), so every answer goes old.
    nonisolated static func touched(by path: String) -> [String]? {
        let head = path.split(separator: "/").first.map(String.init) ?? path
        switch head {
        case "food":
            // Water and diary entries leave the product lists as they are.
            let lists = path.hasPrefix("food/items") || path.hasPrefix("food/entries") ? ["food/recent", "food/items"] : []
            // The plan's rows are ticked from the diary.
            return ["food/day", "food/week", "food/water", "food/plan", "today", "now/day"] + lists
        case "money": return ["money", "today"]
        case "habits": return ["habits", "today"]
        case "tasks": return ["tasks", "today", "now/day"]
        case "notes": return ["notes"]
        case "goals": return ["goals", "today"]
        case "travel": return ["travel", "today"]
        case "practice": return ["practice"]
        case "medical": return ["medical"]
        case "github": return ["github"]
        case "files": return ["files", "medical", "travel"]
        case "workout": return ["workout", "now/day"]
        case "fitness": return path.hasPrefix("fitness/measurements") ? ["fitness/measurements"] : ["fitness"]
        case "now", "today": return ["now", "today"]
        case "auth": return []
        // A message to Ani changes nothing until an action is confirmed.
        case "ani": return path.hasPrefix("ani/actions") ? nil : []
        default: return nil
        }
    }
}
