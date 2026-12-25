import Foundation
import XCTest
import WorkspaceCore

final class GitWorkspaceDiscoveryTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        return path
    }

    private func git(_ args: [String], at dir: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", dir.path] + args
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
        environment["GIT_CONFIG_SYSTEM"] = "/dev/null"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "WorkspaceRelayGitFixture", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "Synthetic Git command failed: " + args.joined(separator: " ")])
        }
    }

    func testLinkedWorktreeUsesItsOwnCheckoutRoot() throws {
        let parent = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let primary = parent.appendingPathComponent("primary")
        let linked = parent.appendingPathComponent("linked")
        try FileManager.default.createDirectory(at: primary, withIntermediateDirectories: false)
        try git(["-c", "init.templateDir=", "init", "-q"], at: primary)
        try Data("fixture".utf8).write(to: primary.appendingPathComponent("fixture.txt"))
        try git(["add", "fixture.txt"], at: primary)
        try git(["-c", "user.name=Workspace Relay QA", "-c", "user.email=fixture@example.test",
                 "commit", "--no-gpg-sign", "-qm", "Synthetic fixture"], at: primary)
        try git(["worktree", "add", "--quiet", "--detach", linked.path, "HEAD"], at: primary)
        XCTAssertEqual(GitProject.root(for: linked.appendingPathComponent("fixture.txt").path),
                       linked.resolvingSymlinksInPath().path)
        XCTAssertEqual(GitProject.root(for: primary.path), primary.resolvingSymlinksInPath().path)
    }

    func testNearestNestedRepositoryWins() throws {
        let outer = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: outer) }
        let nested = outer.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        try git(["-c", "init.templateDir=", "init", "-q"], at: outer)
        try git(["-c", "init.templateDir=", "init", "-q"], at: nested)
        XCTAssertEqual(GitProject.root(for: nested.path), nested.resolvingSymlinksInPath().path)
    }

    func testRemoteForAttributionHasNoCredentialsOrTrackingValues() throws {
        let repo = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: repo) }
        try git(["-c", "init.templateDir=", "init", "-q"], at: repo)
        try git(["remote", "add", "origin", "https://fixture-user:example-only@example.test/org/demo.git?test=value#local"], at: repo)
        XCTAssertEqual(GitProject.remote(for: repo.path)?.absoluteString, "https://example.test/org/demo.git")
    }
}
