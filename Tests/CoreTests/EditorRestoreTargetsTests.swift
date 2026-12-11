import Foundation
import XCTest
import WorkspaceCore

final class EditorRestoreTargetsTests: XCTestCase {
    private let root = "/example/repo"

    func testRestoresSpecificWorkspaceAndItsDocument() {
        let window = SavedWindow(bundleID: "editor", title: "file.swift", path: "/example/repo/ui/file.swift",
                                 frame: nil, workspacePath: "/example/repo/ui")
        let target = EditorRestoreTargets(window: window, repoRoot: root) { $0 == "/example/repo/ui" }
        XCTAssertEqual(target.workspace, "/example/repo/ui")
        XCTAssertEqual(target.document, "/example/repo/ui/file.swift")
    }

    func testUnavailableWorkspaceFallsBackButKeepsDocumentForReporting() {
        let window = SavedWindow(bundleID: "editor", title: "file.swift", path: "/example/repo/ui/file.swift",
                                 frame: nil, workspacePath: "/example/repo/ui")
        let target = EditorRestoreTargets(window: window, repoRoot: root) { _ in false }
        XCTAssertEqual(target.workspace, root)
        XCTAssertEqual(target.document, window.path)
    }

    func testLegacyFolderSnapshotIsStillDecodedAndRestored() throws {
        let data = Data(#"{"bundleID":"editor","title":"ui","path":"/example/repo/ui"}"#.utf8)
        let window = try JSONDecoder().decode(SavedWindow.self, from: data)
        XCTAssertNil(window.workspacePath)
        let target = EditorRestoreTargets(window: window, repoRoot: root) { $0 == window.path }
        XCTAssertEqual(target.workspace, window.path)
        XCTAssertNil(target.document)
    }
}
