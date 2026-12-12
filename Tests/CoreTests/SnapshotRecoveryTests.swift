import Foundation
import SQLite3
import XCTest
import WorkspaceCore

final class SnapshotRecoveryTests: XCTestCase {
    func testDamageDoesNotHideOtherProjectsOrPreventAnExclusionPurge() throws {
        let path = try temporaryDatabasePath()
        let healthy = project("/fixture/healthy", apps: ["editor", "excluded"])
        let corrupt = project("/fixture/corrupt", apps: ["editor"])
        let wrongKey = project("/fixture/wrong-key", apps: ["editor"])
        do {
            let store = try SnapshotStore(path: path)
            for snapshot in [healthy, corrupt, wrongKey] {
                XCTAssertTrue(try store.saveIfChanged(snapshot))
            }
        }
        // Inject only synthetic data directly into a temporary database.
        try execute(path, """
            UPDATE snapshots SET body = CAST('not JSON' AS BLOB) WHERE root = '/fixture/corrupt';
            UPDATE snapshots SET body = (SELECT body FROM snapshots WHERE root = '/fixture/healthy')
                WHERE root = '/fixture/wrong-key';
            """)

        let store = try SnapshotStore(path: path)
        XCTAssertEqual(try store.all().map(\.root), [healthy.root])
        try store.purge(CaptureBlocklist(apps: ["excluded"]))
        let survivors = try store.all()
        XCTAssertEqual(survivors.map(\.root), [healthy.root])
        XCTAssertEqual(survivors.first?.windows.map(\.bundleID), ["editor"])
        XCTAssertEqual(try rowCount(path), 1, "The unsafe rows must be removed, not just hidden")
    }

    func testCaptureCanReplaceAnUnreadableRecord() throws {
        let path = try temporaryDatabasePath()
        let snapshot = project("/fixture/recover", apps: ["editor"])
        do {
            let store = try SnapshotStore(path: path)
            XCTAssertTrue(try store.saveIfChanged(snapshot))
        }
        try execute(path, "UPDATE snapshots SET body = CAST('not JSON' AS BLOB)")
        let store = try SnapshotStore(path: path)
        XCTAssertTrue(try store.all().isEmpty)
        XCTAssertTrue(try store.saveIfChanged(snapshot))
        let recovered = try XCTUnwrap(store.all().first)
        XCTAssertTrue(recovered.sameWorkspace(as: snapshot))
        XCTAssertFalse(try store.saveIfChanged(snapshot))
    }

    func testStartupRepairsBadIndexTypesAndPurgesOnlyUnusableRows() throws {
        let path = try temporaryDatabasePath()
        let healthy = project("/fixture/healthy", apps: ["editor", "excluded"])
        let badBody = project("/fixture/bad-body", apps: ["editor"])
        let badKey = project("/fixture/bad-key", apps: ["editor"])
        let badTime = project("/fixture/bad-time", apps: ["editor", "excluded"])
        let infiniteTime = project("/fixture/infinite-time", apps: ["editor"])
        do {
            let store = try SnapshotStore(path: path)
            for fixture in [healthy, badBody, badKey, badTime, infiniteTime] {
                XCTAssertTrue(try store.saveIfChanged(fixture))
            }
            try store.recordActivity(root: healthy.root, at: Date(timeIntervalSince1970: 200))
        }
        try execute(path, """
            UPDATE snapshots SET body = 123 WHERE root = '/fixture/bad-body';
            UPDATE snapshots SET root = CAST(root AS BLOB) WHERE root = '/fixture/bad-key';
            INSERT INTO snapshots (root, last_active, body)
                SELECT root || char(0) || 'suffix', last_active, body FROM snapshots WHERE root = '/fixture/healthy';
            UPDATE snapshots SET last_active = 'not a date' WHERE root = '/fixture/bad-time';
            UPDATE snapshots SET last_active = 1e999 WHERE root = '/fixture/infinite-time';
            """)

        do {
            let store = try SnapshotStore(path: path)
            XCTAssertEqual(try store.all().map(\.root), [healthy.root, badTime.root, infiniteTime.root])
        }
        let opened = try SnapshotStore.openForCapture(path: path, blocklist: .init(apps: ["excluded"]))
        XCTAssertEqual(opened.snapshots.map(\.root), [healthy.root, badTime.root, infiniteTime.root])
        XCTAssertEqual(opened.snapshots.map { $0.lastActive.timeIntervalSince1970 }, [200, 100, 100])
        XCTAssertTrue(opened.snapshots.allSatisfy { $0.windows.map(\.bundleID) == ["editor"] })
        XCTAssertEqual(try rowCount(path), 3, "Bad body and key rows, including the NUL alias, must be deleted")
        XCTAssertEqual(try rowCount(path, sql: """
            SELECT COUNT(*) FROM snapshots
            WHERE typeof(root) = 'text' AND typeof(body) = 'blob'
            AND typeof(last_active) = 'real' AND last_active BETWEEN 100 AND 200
            """), 3, "Recovered time and exclusion purges must persist to disk")
    }

    func testCaptureReplacesInvalidTimestampEvenWhenWorkspaceIsUnchanged() throws {
        let path = try temporaryDatabasePath()
        let snapshot = project("/fixture/recover-time", apps: ["editor"])
        do {
            let store = try SnapshotStore(path: path)
            XCTAssertTrue(try store.saveIfChanged(snapshot))
        }
        try execute(path, "UPDATE snapshots SET last_active = 'not a date'")
        let store = try SnapshotStore(path: path)
        XCTAssertTrue(try store.saveIfChanged(snapshot))
        XCTAssertFalse(try store.saveIfChanged(snapshot))
        XCTAssertEqual(try rowCount(path, sql: """
            SELECT COUNT(*) FROM snapshots WHERE typeof(last_active) = 'real' AND last_active = 100
            """), 1)
    }

    private func project(_ root: String, apps: [String]) -> ProjectSnapshot {
        ProjectSnapshot(root: root, lastActive: Date(timeIntervalSince1970: 100),
                        windows: apps.map { SavedWindow(bundleID: $0, title: "Fixture",
                                                        path: root + "/fixture.txt", frame: nil) })
    }

    private func temporaryDatabasePath() throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("snapshots.sqlite").path
    }

    private func withSQLite<Value>(_ path: String, _ body: (OpaquePointer) throws -> Value) throws -> Value {
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE, nil)
        defer { sqlite3_close(handle) }
        XCTAssertEqual(status, SQLITE_OK, "Could not open the synthetic fixture database: \(status)")
        return try body(XCTUnwrap(handle))
    }

    private func execute(_ path: String, _ sql: String) throws {
        try withSQLite(path) { db in
            XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        }
    }

    private func rowCount(_ path: String, sql: String = "SELECT COUNT(*) FROM snapshots") throws -> Int {
        try withSQLite(path) { db in
            var query: OpaquePointer?
            defer { sqlite3_finalize(query) }
            XCTAssertEqual(sqlite3_prepare_v2(db, sql, -1, &query, nil), SQLITE_OK)
            let prepared = try XCTUnwrap(query)
            XCTAssertEqual(sqlite3_step(prepared), SQLITE_ROW)
            return Int(sqlite3_column_int(prepared, 0))
        }
    }
}
