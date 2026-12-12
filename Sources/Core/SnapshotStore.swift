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
            try Row.fetchAll(db, sql: "SELECT root, last_active, body FROM snapshots ORDER BY last_active DESC, root")
                .compactMap { row in
                    let root: String = row["root"]
                    let body: Data = row["body"]
                    let timestamp: Double = row["last_active"]
                    guard var snapshot = Self.decode(body, for: root) else { return nil }
                    snapshot.lastActive = Date(timeIntervalSince1970: timestamp)
                    return snapshot
                }
        }
    }

    @discardableResult
    public func saveIfChanged(_ snapshot: ProjectSnapshot) throws -> Bool {
        try db.write { db in
            if let old = try Data.fetchOne(db, sql: "SELECT body FROM snapshots WHERE root = ?", arguments: [snapshot.root]),
               Self.decode(old, for: snapshot.root)?.sameWorkspace(as: snapshot) == true {
                return false
            }
            let body = try JSONEncoder().encode(snapshot)
            try db.execute(sql: """
                INSERT INTO snapshots (root, last_active, body) VALUES (?, ?, ?)
                ON CONFLICT(root) DO UPDATE SET last_active = MAX(snapshots.last_active, excluded.last_active), body = excluded.body
                """, arguments: [snapshot.root, snapshot.lastActive.timeIntervalSince1970, body])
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
            let rows = try Row.fetchAll(db, sql: "SELECT root, body FROM snapshots")
            for row in rows {
                let root: String = row["root"]
                let body: Data = row["body"]
                // An invalid payload cannot be checked against the exclusions.
                // Remove it rather than rolling back purges for healthy projects.
                let original = Self.decode(body, for: root)
                let filtered = original.map(blocklist.filtered)
                if let original, let filtered, !filtered.windows.isEmpty || !filtered.tabs.isEmpty {
                    if !original.sameWorkspace(as: filtered) {
                        try db.execute(sql: "UPDATE snapshots SET body = ? WHERE root = ?",
                                       arguments: [JSONEncoder().encode(filtered), root])
                    }
                } else {
                    try db.execute(sql: "DELETE FROM snapshots WHERE root = ?", arguments: [root])
                }
            }
        }
    }

    // SQLite is authoritative about which project owns each serialized payload.
    private static func decode(_ body: Data, for root: String) -> ProjectSnapshot? {
        guard let snapshot = try? JSONDecoder().decode(ProjectSnapshot.self, from: body),
              snapshot.root == root else { return nil }
        return snapshot
    }

    public func clear() throws { try db.write { try $0.execute(sql: "DELETE FROM snapshots") } }
}
