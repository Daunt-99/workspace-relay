import Foundation
import XCTest
import WorkspaceCore

final class SnapshotStoreStartupTests: XCTestCase {
    func testStartupPurgesExclusionsBeforeReturningUsableStore() throws {
        let folder = try temporaryDirectory()
        let path = folder.appendingPathComponent("snapshots.sqlite").path
        let root = "/fixture/project"
        let retained = SavedWindow(bundleID: "editor", title: "Keep", path: root + "/keep.swift", frame: nil)
        let removed = SavedWindow(bundleID: "excluded", title: "Discard", path: root + "/exclude.txt", frame: nil)

        do {
            let initial = try SnapshotStore(path: path)
            try initial.saveIfChanged(ProjectSnapshot(root: root, windows: [retained, removed]))
        }

        let opened = try SnapshotStore.openForCapture(path: path, blocklist: .init(apps: ["excluded"]))
        XCTAssertEqual(opened.snapshots.map(\.root), [root])
        XCTAssertEqual(opened.snapshots.first?.windows, [retained])
        XCTAssertEqual(try opened.store.all().first?.windows, [retained])
    }

    func testUnusableDatabasePathDoesNotReturnAnInMemoryFallback() throws {
        let folder = try temporaryDirectory()
        let blockedParent = folder.appendingPathComponent("not-a-directory")
        try Data("synthetic file".utf8).write(to: blockedParent)
        let path = blockedParent.appendingPathComponent("snapshots.sqlite").path
        XCTAssertThrowsError(try SnapshotStore.openForCapture(path: path, blocklist: .init()))
        XCTAssertEqual(try String(contentsOf: blockedParent, encoding: .utf8), "synthetic file")
    }

    private func temporaryDirectory() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }
}
