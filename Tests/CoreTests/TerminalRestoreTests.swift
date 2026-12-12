import Foundation
import XCTest
import WorkspaceCore

final class TerminalRestoreTests: XCTestCase {
    func testUsesRealFolderAndFallsBackWhenFolderIsNowAFileOrGone() throws {
        let fixture = try temporaryDirectory()
        let root = fixture.appendingPathComponent("repo", isDirectory: true)
        let folder = root.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = try XCTUnwrap(RestoreReuse.terminalTarget(savedDirectory: folder.path, projectRoot: root.path))
        XCTAssertEqual(original.directory, folder.path)
        XCTAssertFalse(original.usedProjectRootFallback)

        try FileManager.default.removeItem(at: folder)
        let missing = try XCTUnwrap(RestoreReuse.terminalTarget(savedDirectory: folder.path, projectRoot: root.path))
        XCTAssertEqual(missing.directory, root.path)
        XCTAssertTrue(missing.usedProjectRootFallback)

        try Data("replacement file".utf8).write(to: URL(fileURLWithPath: folder.path, isDirectory: false))
        let replaced = try XCTUnwrap(RestoreReuse.terminalTarget(savedDirectory: folder.path, projectRoot: root.path))
        XCTAssertEqual(replaced.directory, root.path)
        XCTAssertTrue(replaced.usedProjectRootFallback)

        try FileManager.default.removeItem(at: root)
        XCTAssertNil(RestoreReuse.terminalTarget(savedDirectory: folder.path, projectRoot: root.path))
    }

    func testDoesNotEscapeThroughAChildSymlinkOrFollowAReplacementRoot() throws {
        let fixture = try temporaryDirectory()
        let root = fixture.appendingPathComponent("repo", isDirectory: true)
        let outside = fixture.appendingPathComponent("repo-other", isDirectory: true)
        let link = root.appendingPathComponent("linked", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        let escaped = try XCTUnwrap(RestoreReuse.terminalTarget(savedDirectory: link.path, projectRoot: root.path))
        XCTAssertEqual(escaped.directory, root.path)
        XCTAssertTrue(escaped.usedProjectRootFallback)
        let sibling = try XCTUnwrap(RestoreReuse.terminalTarget(savedDirectory: outside.path, projectRoot: root.path))
        XCTAssertTrue(sibling.usedProjectRootFallback, "A shared path prefix does not establish containment")

        try FileManager.default.removeItem(at: root)
        try FileManager.default.createSymbolicLink(at: root, withDestinationURL: outside)
        XCTAssertNil(RestoreReuse.terminalTarget(savedDirectory: root.path, projectRoot: root.path))
    }

    func testPlacementRequiresASelectedSessionAtTheRightDirectory() {
        let wanted = "/fixture/repo"
        let unrelated = TerminalSessionEvidence(directory: "/fixture/other", windowTitle: "Saved title", isSelected: true)
        let background = TerminalSessionEvidence(directory: wanted, windowTitle: "Background tab", isSelected: false)
        let correct = TerminalSessionEvidence(directory: wanted, windowTitle: "Current title", isSelected: true)
        XCTAssertNil(RestoreReuse.terminalPlacementTitle(directory: wanted, preferredTitle: "Saved title",
                                                         sessions: [unrelated, background]))
        XCTAssertEqual(RestoreReuse.terminalPlacementTitle(directory: wanted, preferredTitle: "Saved title",
                                                           sessions: [unrelated, background, correct]), "Current title")

        let ambiguous = TerminalSessionEvidence(directory: "/fixture/other", windowTitle: "Current title", isSelected: true)
        XCTAssertNil(RestoreReuse.terminalPlacementTitle(directory: wanted, preferredTitle: "Current title",
                                                         sessions: [correct, ambiguous]))
        let second = TerminalSessionEvidence(directory: wanted, windowTitle: "Second project window", isSelected: true)
        XCTAssertNil(RestoreReuse.terminalPlacementTitle(directory: wanted, preferredTitle: "Saved title",
                                                         sessions: [correct, second]))
        XCTAssertEqual(RestoreReuse.terminalPlacementTitle(directory: wanted, preferredTitle: "Current title",
                                                           sessions: [correct, second]), "Current title")
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }
}
