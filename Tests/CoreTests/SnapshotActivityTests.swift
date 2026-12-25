import Foundation
import XCTest
import WorkspaceCore

final class SnapshotActivityTests: XCTestCase {
    func testProjectActivationSurvivesDiskReopenWithoutChangingLayout() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("snapshots.sqlite").path
        let root = "/example/relay"
        let first = Date(timeIntervalSince1970: 100)
        let recent = Date(timeIntervalSince1970: 250)
        let window = SavedWindow(bundleID: "editor", title: "README", path: root + "/README.md", frame: nil)
        let original = ProjectSnapshot(root: root, lastActive: first, windows: [window])
        do {
            let store = try SnapshotStore(path: path)
            XCTAssertTrue(try store.saveIfChanged(original))
            try store.recordActivity(root: root, at: recent)
            try store.recordActivity(root: root, at: first)
            try store.recordActivity(root: "/different/root", at: recent)
            XCTAssertFalse(try store.saveIfChanged(original))
        }
        let reopened = try SnapshotStore(path: path)
        let restored = try reopened.all()
        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored.first?.lastActive, recent)
        XCTAssertTrue(try XCTUnwrap(restored.first).sameWorkspace(as: original))
    }

    func testOlderPendingLayoutCannotRollBackActivity() throws {
        let store = try SnapshotStore()
        let root = "/example/relay"
        let first = Date(timeIntervalSince1970: 100)
        let recent = Date(timeIntervalSince1970: 250)
        var snapshot = ProjectSnapshot(root: root, lastActive: first)
        XCTAssertTrue(try store.saveIfChanged(snapshot))
        try store.recordActivity(root: root, at: recent)
        snapshot.windows = [.init(bundleID: "editor", title: "new", path: root + "/new.txt", frame: nil)]
        XCTAssertTrue(try store.saveIfChanged(snapshot))
        XCTAssertEqual(try store.all().first?.lastActive, recent)
        XCTAssertEqual(try store.all().first?.windows, snapshot.windows)
    }
}
