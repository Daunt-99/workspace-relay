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

    private func rowCount(_ path: String) throws -> Int {
        try withSQLite(path) { db in
            var query: OpaquePointer?
            defer { sqlite3_finalize(query) }
            XCTAssertEqual(sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM snapshots", -1, &query, nil), SQLITE_OK)
            let prepared = try XCTUnwrap(query)
            XCTAssertEqual(sqlite3_step(prepared), SQLITE_ROW)
            return Int(sqlite3_column_int(prepared, 0))
        }
    }
}
