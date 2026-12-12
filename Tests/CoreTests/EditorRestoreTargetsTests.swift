import Foundation
import XCTest
import WorkspaceCore

final class EditorRestoreTargetsTests: XCTestCase {
    func testRestoresWorkspaceAndDocumentThroughInProjectLinks() throws {
        let folder = try fixture()
        let root = try repository(in: folder, name: "repo")
        let ui = root.appendingPathComponent("ui", isDirectory: true)
        try FileManager.default.createDirectory(at: ui, withIntermediateDirectories: false)
        let document = ui.appendingPathComponent("file.swift")
        try Data("fixture".utf8).write(to: document)
        let folderLink = root.appendingPathComponent("ui-link")
        let documentLink = root.appendingPathComponent("file-link")
        try FileManager.default.createSymbolicLink(at: folderLink, withDestinationURL: ui)
        try FileManager.default.createSymbolicLink(at: documentLink, withDestinationURL: document)

        let saved = window(path: documentLink, workspace: folderLink)
        let target = try XCTUnwrap(EditorRestoreTargetResolver.resolve(window: saved, repoRoot: root.path))
        XCTAssertEqual(target.workspace, ui.path)
        XCTAssertEqual(target.document, document.path)
        XCTAssertNil(target.unavailableWorkspace)
        XCTAssertNil(target.unavailableDocument)
    }

    func testRejectsReplacedLinksAndFallsBackOnlyToTheVerifiedRoot() throws {
        let folder = try fixture()
        let root = try repository(in: folder, name: "repo")
        let other = try repository(in: folder, name: "repo-sibling")
        let outside = other.appendingPathComponent("outside.swift")
        try Data("synthetic outside file".utf8).write(to: outside)
        let workspace = root.appendingPathComponent("workspace")
        let file = root.appendingPathComponent("file.swift")
        try FileManager.default.createSymbolicLink(at: workspace, withDestinationURL: other)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: outside)

        let saved = window(path: file, workspace: workspace)
        let target = try XCTUnwrap(EditorRestoreTargetResolver.resolve(window: saved, repoRoot: root.path))
        XCTAssertEqual(target.workspace, root.path)
        XCTAssertNil(target.document)
        XCTAssertEqual(target.unavailableWorkspace, workspace.path)
        XCTAssertEqual(target.unavailableDocument, file.path)

        try FileManager.default.removeItem(at: root)
        try FileManager.default.createSymbolicLink(at: root, withDestinationURL: other)
        XCTAssertNil(EditorRestoreTargetResolver.resolve(window: saved, repoRoot: root.path))
    }

    func testLinkedWorktreeAndNestedRepoAreNotMistakenForThePrimaryCheckout() throws {
        let folder = try fixture()
        let root = try repository(in: folder, name: "primary")
        let file = root.appendingPathComponent("fixture.swift")
        try Data("fixture".utf8).write(to: file)
        try git(["add", "fixture.swift"], in: root)
        try git(["-c", "user.name=Relay Fixture", "-c", "user.email=fixture@example.test",
                 "commit", "--no-gpg-sign", "-qm", "Fixture"], in: root)

        let linked = folder.appendingPathComponent("linked", isDirectory: true)
        try git(["worktree", "add", "--quiet", "--detach", linked.path, "HEAD"], in: root)
        let ownFile = linked.appendingPathComponent("fixture.swift")
        let own = try XCTUnwrap(EditorRestoreTargetResolver.resolve(
            window: window(path: ownFile, workspace: linked), repoRoot: linked.path))
        XCTAssertEqual(own.workspace, linked.path)
        XCTAssertEqual(own.document, ownFile.path)
        let fromOtherCheckout = try XCTUnwrap(EditorRestoreTargetResolver.resolve(
            window: window(path: file, workspace: root), repoRoot: linked.path))
        XCTAssertNil(fromOtherCheckout.document)
        XCTAssertEqual(fromOtherCheckout.workspace, linked.path)

        let nested = try repository(in: root, name: "nested")
        let nestedFile = nested.appendingPathComponent("fixture.swift")
        try Data("fixture".utf8).write(to: nestedFile)
        let fromNested = try XCTUnwrap(EditorRestoreTargetResolver.resolve(
            window: window(path: nestedFile, workspace: nested), repoRoot: root.path))
        XCTAssertNil(fromNested.document)
        XCTAssertEqual(fromNested.workspace, root.path)
    }

    func testLegacyFolderAndMissingDocumentAreHandledSeparately() throws {
        let folder = try fixture()
        let root = try repository(in: folder, name: "repo")
        let workspace = root.appendingPathComponent("editor.code-workspace")
        try Data("{}".utf8).write(to: workspace)
        let ui = root.appendingPathComponent("ui", isDirectory: true)
        try FileManager.default.createDirectory(at: ui, withIntermediateDirectories: false)

        let legacyData = try JSONSerialization.data(withJSONObject: ["bundleID": "editor", "title": "ui", "path": ui.path])
        let legacy = try JSONDecoder().decode(SavedWindow.self, from: legacyData)
        let legacyTargets = try XCTUnwrap(EditorRestoreTargetResolver.resolve(window: legacy, repoRoot: root.path))
        XCTAssertEqual(legacyTargets.workspace, ui.path)
        XCTAssertNil(legacyTargets.document)

        let missing = root.appendingPathComponent("missing.swift")
        let current = window(path: missing, workspace: workspace)
        let target = try XCTUnwrap(EditorRestoreTargetResolver.resolve(window: current, repoRoot: root.path))
        XCTAssertEqual(target.workspace, workspace.path)
        XCTAssertNil(target.document)
        XCTAssertEqual(target.unavailableDocument, missing.path)
    }

    private func window(path: URL, workspace: URL) -> SavedWindow {
        SavedWindow(bundleID: "editor", title: "fixture", path: path.path,
                    frame: nil, workspacePath: workspace.path)
    }

    private func fixture() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func repository(in parent: URL, name: String) throws -> URL {
        let repo = parent.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: false)
        try git(["-c", "init.templateDir=", "init", "-q"], in: repo)
        return repo
    }

    private func git(_ arguments: [String], in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", folder.path] + arguments
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }
}
