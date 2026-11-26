import Foundation
import SQLite3

/// Local storage: one SQLite file in Application Support. Nothing leaves the device.
///  - `items`: library records as JSON documents (unknown fields from newer versions/backups are kept on save).
///  - `events`: the activity journal (viewings, episodes, play sessions…), indexed by item and date.
///  - `kv`: lists, goals, settings, intelligence memory, discovery cache.
public final class Store: @unchecked Sendable {
    public static let schemaVersion = 1
    public let dir: URL
    var dbURL: URL { dir.appendingPathComponent("library.sqlite") }
    public var imagesDir: URL { dir.appendingPathComponent("images", isDirectory: true) }
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public enum StoreError: Error, LocalizedError {
        case open, sql(String)
        public var errorDescription: String? {
            switch self { case .open: return "Could not open the database"; case .sql(let m): return "Database error: \(m)" }
        }
    }

    public init(directory: URL) throws {
        dir = directory
        try FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        try open()
    }
    deinit { sqlite3_close(db) }

    private func open() throws {
        if sqlite3_open(dbURL.path, &db) != SQLITE_OK { throw StoreError.open }
        try exec("PRAGMA journal_mode=WAL")
        try exec("PRAGMA foreign_keys=OFF")
        try exec("CREATE TABLE IF NOT EXISTS items(id TEXT PRIMARY KEY, kind TEXT NOT NULL, json TEXT NOT NULL, updated REAL NOT NULL DEFAULT 0)")
        try exec("CREATE TABLE IF NOT EXISTS events(id TEXT PRIMARY KEY, item TEXT NOT NULL, kind TEXT NOT NULL, date REAL NOT NULL, json TEXT NOT NULL)")
        try exec("CREATE INDEX IF NOT EXISTS events_item ON events(item)")
        try exec("CREATE INDEX IF NOT EXISTS events_date ON events(date)")
        try exec("CREATE TABLE IF NOT EXISTS kv(k TEXT PRIMARY KEY, json TEXT NOT NULL)")
        try exec("CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT NOT NULL)")
        try exec("INSERT OR IGNORE INTO meta(k,v) VALUES('schema','\(Store.schemaVersion)')")
    }

    private func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
            let m = err.map { String(cString: $0) } ?? "?"; sqlite3_free(err); throw StoreError.sql(m)
        }
    }

    private func query(_ sql: String, bind: [String] = [], row: (OpaquePointer) -> Void) {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let s = st else { return }
        defer { sqlite3_finalize(s) }
        for (i, b) in bind.enumerated() { sqlite3_bind_text(s, Int32(i + 1), b, -1, transient) }
        while sqlite3_step(s) == SQLITE_ROW { row(s) }
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .millisecondsSince1970; e.outputFormatting = [.withoutEscapingSlashes]; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .millisecondsSince1970; return d }()

    /// Encodes `value`, then lays it over the JSON already stored for the record so keys this version doesn't know survive.
    static func preserving<T: Encodable>(_ value: T, over old: String?) throws -> String {
        let fresh = try JSONValue.parse(encoder.encode(value))
        guard let old, let prev = try? JSONValue.parse(old) else { return String(decoding: try fresh.encoded(), as: UTF8.self) }
        return String(decoding: try merge(prev, fresh, value: value).encoded(), as: UTF8.self)
    }

    /// Keeps keys of `old` that the Swift type doesn't declare (from a newer version or another tool).
    /// Keys the type declares follow the new value — so clearing a field really clears it.
    /// Only structs are walked; dictionaries and arrays are replaced whole (their keys are data, not schema).
    static func merge(_ old: JSONValue, _ new: JSONValue, value: Any) -> JSONValue {
        let m = Mirror(reflecting: value)
        guard m.displayStyle == .struct, case .object(let o) = old, case .object(var n) = new else { return new }
        var children: [String: Any] = [:]
        for c in m.children { if let l = c.label { children[l] = c.value } }
        for (k, v) in o where children[k] == nil { n[k] = v }
        for (k, nv) in n {
            guard let ov = o[k], let child = children[k] else { continue }
            let cm = Mirror(reflecting: child)
            let unwrapped: Any? = cm.displayStyle == .optional ? cm.children.first?.value : child
            if let u = unwrapped { n[k] = merge(ov, nv, value: u) }
        }
        return .object(n)
    }

    // MARK: Items

    public func loadItems() -> [MediaItem] {
        lock.lock(); defer { lock.unlock() }
        var out: [MediaItem] = []
        query("SELECT json FROM items") { st in
            if let c = sqlite3_column_text(st, 0), let it = try? Store.decoder.decode(MediaItem.self, from: Data(String(cString: c).utf8)) { out.append(it) }
        }
        return out
    }

    private func rawJSON(_ table: String, _ id: String) -> String? {
        var out: String?
        query("SELECT json FROM \(table) WHERE id=?", bind: [id]) { st in if let c = sqlite3_column_text(st, 0) { out = String(cString: c) } }
        return out
    }

    public func save(_ items: [MediaItem], overlay: [String: JSONValue] = [:]) throws {
        guard !items.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        try exec("BEGIN IMMEDIATE")
        do {
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO items(id,kind,json,updated) VALUES(?,?,?,?)", -1, &st, nil) == SQLITE_OK else { throw StoreError.sql("prepare items") }
            defer { sqlite3_finalize(st) }
            for it in items where !it.id.isEmpty && !it.meta.title.trimmingCharacters(in: .whitespaces).isEmpty {
                let json = try Store.preserving(it, over: rawJSON("items", it.id) ?? Store.text(overlay[it.id]))
                sqlite3_reset(st)
                sqlite3_bind_text(st, 1, it.id, -1, transient)
                sqlite3_bind_text(st, 2, it.kind.rawValue, -1, transient)
                sqlite3_bind_text(st, 3, json, -1, transient)
                sqlite3_bind_double(st, 4, it.user.updatedAt.timeIntervalSince1970)
                if sqlite3_step(st) != SQLITE_DONE { throw StoreError.sql("insert item \(it.id)") }
            }
            try exec("COMMIT")
        } catch { try? exec("ROLLBACK"); throw error }
    }

    /// Deletes items the user chose to delete, with their activity.
    public func deleteItems(_ ids: [String]) throws {
        lock.lock(); defer { lock.unlock() }
        try exec("BEGIN IMMEDIATE")
        for id in ids {
            for sql in ["DELETE FROM items WHERE id=?", "DELETE FROM events WHERE item=?"] {
                var st: OpaquePointer?
                if sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK {
                    sqlite3_bind_text(st, 1, id, -1, transient); sqlite3_step(st); sqlite3_finalize(st)
                }
            }
        }
        try exec("COMMIT")
    }

    /// Stored JSON documents as they are (for backups — includes fields this version doesn't know).
    public func rawDocuments(_ table: String) -> [JSONValue] {
        precondition(table == "items" || table == "events")
        lock.lock(); defer { lock.unlock() }
        var out: [JSONValue] = []
        query("SELECT json FROM \(table)") { st in
            if let c = sqlite3_column_text(st, 0), let v = try? JSONValue.parse(String(cString: c)) { out.append(v) }
        }
        return out
    }

    // MARK: Events

    public func loadEvents() -> [ActivityEvent] {
        lock.lock(); defer { lock.unlock() }
        var out: [ActivityEvent] = []
        query("SELECT json FROM events ORDER BY date") { st in
            if let c = sqlite3_column_text(st, 0), let e = try? Store.decoder.decode(ActivityEvent.self, from: Data(String(cString: c).utf8)) { out.append(e) }
        }
        return out
    }

    static func text(_ v: JSONValue?) -> String? {
        guard let v, let d = try? v.encoded() else { return nil }
        return String(decoding: d, as: UTF8.self)
    }

    public func saveEvents(_ events: [ActivityEvent], overlay: [String: JSONValue] = [:]) throws {
        guard !events.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        try exec("BEGIN IMMEDIATE")
        do {
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO events(id,item,kind,date,json) VALUES(?,?,?,?,?)", -1, &st, nil) == SQLITE_OK else { throw StoreError.sql("prepare events") }
            defer { sqlite3_finalize(st) }
            for e in events {
                let json = try Store.preserving(e, over: rawJSON("events", e.id) ?? Store.text(overlay[e.id]))
                sqlite3_reset(st)
                sqlite3_bind_text(st, 1, e.id, -1, transient)
                sqlite3_bind_text(st, 2, e.itemID, -1, transient)
                sqlite3_bind_text(st, 3, e.kind.rawValue, -1, transient)
                sqlite3_bind_double(st, 4, e.date.timeIntervalSince1970)
                sqlite3_bind_text(st, 5, json, -1, transient)
                if sqlite3_step(st) != SQLITE_DONE { throw StoreError.sql("insert event") }
            }
            try exec("COMMIT")
        } catch { try? exec("ROLLBACK"); throw error }
    }

    public func deleteEvents(_ ids: [String]) throws {
        lock.lock(); defer { lock.unlock() }
        for id in ids {
            var st: OpaquePointer?
            if sqlite3_prepare_v2(db, "DELETE FROM events WHERE id=?", -1, &st, nil) == SQLITE_OK {
                sqlite3_bind_text(st, 1, id, -1, transient); sqlite3_step(st); sqlite3_finalize(st)
            }
        }
    }

    // MARK: Key/value (Codable)

    public func get<T: Decodable>(_ key: String, as: T.Type) -> T? {
        lock.lock(); defer { lock.unlock() }
        var out: T?
        query("SELECT json FROM kv WHERE k=?", bind: [key]) { st in
            if let c = sqlite3_column_text(st, 0) { out = try? Store.decoder.decode(T.self, from: Data(String(cString: c).utf8)) }
        }
        return out
    }
    public func getRaw(_ key: String) -> JSONValue? {
        lock.lock(); defer { lock.unlock() }
        var out: JSONValue?
        query("SELECT json FROM kv WHERE k=?", bind: [key]) { st in if let c = sqlite3_column_text(st, 0) { out = try? JSONValue.parse(String(cString: c)) } }
        return out
    }
    public func set<T: Encodable>(_ key: String, _ value: T) throws {
        let json = String(decoding: try Store.encoder.encode(value), as: UTF8.self)
        try setRawJSON(key, json)
    }
    public func setRaw(_ key: String, _ value: JSONValue) throws { try setRawJSON(key, String(decoding: try value.encoded(), as: UTF8.self)) }
    private func setRawJSON(_ key: String, _ json: String) throws {
        lock.lock(); defer { lock.unlock() }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO kv(k,json) VALUES(?,?)", -1, &st, nil) == SQLITE_OK else { throw StoreError.sql("kv") }
        defer { sqlite3_finalize(st) }
        sqlite3_bind_text(st, 1, key, -1, transient); sqlite3_bind_text(st, 2, json, -1, transient)
        if sqlite3_step(st) != SQLITE_DONE { throw StoreError.sql("kv step") }
    }
    public func removeKey(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        var st: OpaquePointer?
        if sqlite3_prepare_v2(db, "DELETE FROM kv WHERE k=?", -1, &st, nil) == SQLITE_OK { sqlite3_bind_text(st, 1, key, -1, transient); sqlite3_step(st); sqlite3_finalize(st) }
    }
    public func keys(prefix: String) -> [String] {
        lock.lock(); defer { lock.unlock() }
        var out: [String] = []
        query("SELECT k FROM kv WHERE k LIKE ?", bind: [prefix + "%"]) { st in if let c = sqlite3_column_text(st, 0) { out.append(String(cString: c)) } }
        return out
    }

    // MARK: Rollback point

    var snapshotURL: URL { dir.appendingPathComponent("library.rollback.sqlite") }
    public var hasRollbackPoint: Bool { FileManager.default.fileExists(atPath: snapshotURL.path) }
    public var rollbackPointDate: Date? { (try? FileManager.default.attributesOfItem(atPath: snapshotURL.path))?[.modificationDate] as? Date }

    /// A full copy of the database (VACUUM INTO is safe while in use).
    public func makeRollbackPoint() throws {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: snapshotURL)
        try exec("VACUUM INTO '\(snapshotURL.path.replacingOccurrences(of: "'", with: "''"))'")
    }

    /// Restores the database to the last rollback point.
    public func rollback() throws {
        lock.lock(); defer { lock.unlock() }
        guard hasRollbackPoint else { return }
        sqlite3_close(db); db = nil
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(at: URL(fileURLWithPath: dbURL.path + suffix)) }
        try FileManager.default.copyItem(at: snapshotURL, to: dbURL)
        try open()
    }

    /// Database size in bytes (settings › storage).
    public var databaseBytes: Int64 {
        ["", "-wal"].reduce(Int64(0)) { acc, s in
            acc + (((try? FileManager.default.attributesOfItem(atPath: dbURL.path + s))?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }
}
