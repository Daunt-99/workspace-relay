import Foundation
import GRDB

public final class SnapshotStore {
    private let db: DatabaseQueue

    public init(path: String? = nil) throws {
        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA secure_delete = ON")
        }
        if let path {
            let fm = FileManager.default
            // Before SQLite creates a file, ensure its enclosing directory is private.
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if !fm.fileExists(atPath: path) {
                guard fm.createFile(atPath: path, contents: Data(), attributes: [.posixPermissions: 0o600]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
            }
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
            db = try DatabaseQueue(path: path, configuration: config)
        } else {
            db = try DatabaseQueue(configuration: config)
        }
        var migrator = DatabaseMigrator()
        migrator.registerMigration("rolling-snapshots-v1") { db in
            try db.execute(sql: """
                CREATE TABLE snapshots (
                    root TEXT PRIMARY KEY NOT NULL,
                    last_active REAL NOT NULL,
                    body BLOB NOT NULL
                )
                """)
        }
        try migrator.migrate(db)
    }

    /// Do not publish a usable store until startup privacy cleanup and reads succeed.
    public static func openForCapture(path: String, blocklist: CaptureBlocklist) throws
        -> (store: SnapshotStore, snapshots: [ProjectSnapshot]) {
        let store = try SnapshotStore(path: path)
        try store.purge(blocklist)
        return (store, try store.all())
    }

    public func all() throws -> [ProjectSnapshot] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT typeof(root) AS root_type, CAST(root AS BLOB) AS root_bytes, last_active, body
                FROM snapshots
                """)
                .compactMap { row in
                    guard let root = Self.key(in: row),
                          var snapshot = Self.decodeBody(in: row, for: root) else { return nil }
                    if let timestamp = Self.timestamp(in: row) {
                        snapshot.lastActive = Date(timeIntervalSince1970: timestamp)
                    }
                    return snapshot
                }
                .sorted { $0.lastActive != $1.lastActive ? $0.lastActive > $1.lastActive : $0.root < $1.root }
        }
    }

    @discardableResult
    public func saveIfChanged(_ snapshot: ProjectSnapshot) throws -> Bool {
        try db.write { db in
            let old = try Row.fetchOne(db, sql: "SELECT body, last_active FROM snapshots WHERE root = ?",
                                       arguments: [snapshot.root])
            let previousTime = old.flatMap { Self.timestamp(in: $0) }
            if let old, previousTime != nil,
               Self.decodeBody(in: old, for: snapshot.root)?.sameWorkspace(as: snapshot) == true {
                return false
            }
            let body = try JSONEncoder().encode(snapshot)
            let newTime = snapshot.lastActive.timeIntervalSince1970
            // SQL MAX would prefer a malformed text timestamp over any numeric value.
            let timestamp = max(previousTime ?? newTime, newTime)
            try db.execute(sql: """
                INSERT INTO snapshots (root, last_active, body) VALUES (?, ?, ?)
                ON CONFLICT(root) DO UPDATE SET last_active = excluded.last_active, body = excluded.body
                """, arguments: [snapshot.root, timestamp, body])
            return true
        }
    }

    /// Update only the index timestamp on a genuine project activation.
    /// A project without a saved layout still waits for normal snapshot capture.
    public func recordActivity(root: String, at date: Date) throws {
        let timestamp = date.timeIntervalSince1970
        guard timestamp.isFinite else { return }
        try db.write { db in
            try db.execute(sql: "UPDATE snapshots SET last_active = ? WHERE root = ? AND last_active < ?",
                           arguments: [timestamp, root, timestamp])
        }
    }

    public func purge(_ blocklist: CaptureBlocklist) throws {
        try db.write { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT rowid AS storage_row_id, typeof(root) AS root_type,
                       CAST(root AS BLOB) AS root_bytes, last_active, body
                FROM snapshots
                """)
            for row in rows {
                // `snapshots` is a SQLite rowid table. The generated integer can address
                // the exact row even when the stored primary key is an unreadable BLOB.
                let rowID: Int64 = row["storage_row_id"]
                let original = Self.key(in: row).flatMap { Self.decodeBody(in: row, for: $0) }
                if let original {
                    let filtered = blocklist.filtered(original)
                    if !filtered.windows.isEmpty || !filtered.tabs.isEmpty {
                        let indexedTime = Self.timestamp(in: row)
                        if indexedTime == nil || !original.sameWorkspace(as: filtered) {
                            // The decodable payload still carries its most recent saved
                            // timestamp even if newer activity in the index was damaged.
                            let timestamp = indexedTime ?? original.lastActive.timeIntervalSince1970
                            try db.execute(sql: "UPDATE snapshots SET last_active = ?, body = ? WHERE rowid = ?",
                                           arguments: [timestamp, JSONEncoder().encode(filtered), rowID])
                        }
                        continue
                    }
                }
                // Never retain a payload that cannot be validated against the exclusions.
                try db.execute(sql: "DELETE FROM snapshots WHERE rowid = ?", arguments: [rowID])
            }
        }
    }

    // SQLite's non-STRICT affinity does not enforce storage classes. Read raw
    // values to avoid GRDB's typed subscript traps and implicit conversions.
    private static func key(in row: Row) -> String? {
        // GRDB decodes TEXT via a C string. Read the exact UTF-8 bytes so a
        // damaged key with an embedded NUL cannot masquerade as another project.
        let type: DatabaseValue = row["root_type"]
        let bytes: DatabaseValue = row["root_bytes"]
        guard case .string("text") = type.storage, case let .blob(data) = bytes.storage,
              !data.isEmpty, !data.contains(0),
              let root = String(data: data, encoding: .utf8) else { return nil }
        return root
    }

    private static func timestamp(in row: Row) -> Double? {
        let value: DatabaseValue = row["last_active"]
        switch value.storage {
        case .double(let time): return time.isFinite ? time : nil
        case .int64(let time): return Double(time)
        default: return nil
        }
    }

    // SQLite is authoritative about which project owns each serialized payload.
    private static func decodeBody(in row: Row, for root: String) -> ProjectSnapshot? {
        let value: DatabaseValue = row["body"]
        guard case let .blob(body) = value.storage,
              let snapshot = try? JSONDecoder().decode(ProjectSnapshot.self, from: body),
              snapshot.root.utf8.elementsEqual(root.utf8),
              snapshot.lastActive.timeIntervalSince1970.isFinite else { return nil }
        return snapshot
    }

    public func clear() throws { try db.write { try $0.execute(sql: "DELETE FROM snapshots") } }
}
