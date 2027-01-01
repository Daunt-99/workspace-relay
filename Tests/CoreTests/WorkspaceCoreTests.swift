import CoreGraphics
import Foundation
import XCTest
import WorkspaceCore

final class WorkspaceCoreTests: XCTestCase {
    func testFinderNamesExcludeOnlyTheirSupportedBundleIDs() {
        let rules = CaptureBlocklist(apps: [
            " Google Chrome.app ", "VS Code", "Cursor", "Terminal.app", "iTerm2", "com.example.App"
        ])
        for id in ["com.google.Chrome", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92",
                   "com.apple.Terminal", "com.googlecode.iterm2", "com.example.App"] {
            XCTAssertFalse(rules.allows(app: id), id)
        }
        XCTAssertTrue(rules.allows(app: "com.google.Chrome.beta"))
        XCTAssertTrue(CaptureBlocklist(apps: ["Terminal"]).allows(app: "com.googlecode.iterm2"))
    }

    func testAttributionUsesRemotePathRatherThanHost() throws {
        let tab = SavedTab(title: "Pull requests", url: try XCTUnwrap(URL(string: "https://github.com/owner/example/pulls")))
        let right = ProjectEvidence(root: "/tmp/example", remote: URL(string: "https://github.com/owner/example.git"),
                                    knownPorts: [], overlapSeconds: 0)
        let other = ProjectEvidence(root: "/tmp/other", remote: URL(string: "https://github.com/other/example"),
                                    knownPorts: [], overlapSeconds: 30)
        XCTAssertEqual(TabAttribution.winner(for: tab, candidates: [other, right]), right.root)
        XCTAssertEqual(TabAttribution.score(tab, for: other), 3)
    }

    func testSharedLocalhostPortIsNotEnoughToBreakATie() throws {
        let tab = SavedTab(title: "Development", url: try XCTUnwrap(URL(string: "http://localhost:3000")))
        let a = ProjectEvidence(root: "/tmp/a", remote: nil, knownPorts: [3000], overlapSeconds: 0)
        let b = ProjectEvidence(root: "/tmp/b", remote: nil, knownPorts: [3000], overlapSeconds: 0)
        XCTAssertNil(TabAttribution.winner(for: tab, candidates: [a, b]))
        XCTAssertEqual(TabAttribution.winner(for: tab, candidates: [a]), a.root)
    }

    func testPolicyRejectsSubdomainsAndCredentials() throws {
        let list = CaptureBlocklist(apps: ["COM.GOOGLE.CHROME"], domains: ["Example.com"])
        XCTAssertFalse(list.allows(app: "com.google.Chrome"))
        XCTAssertFalse(list.allows(url: try XCTUnwrap(URL(string: "https://mail.example.com/a"))))
        XCTAssertFalse(list.allows(url: try XCTUnwrap(URL(string: "https://name:secret@allowed.test"))))
        XCTAssertTrue(list.allows(url: try XCTUnwrap(URL(string: "https://different-example.com/a"))))
    }

    func testDisplaysClampAnOversizedWindow() {
        let saved = RelativeFrame(displayID: 7, x: -0.5, y: 0.9, width: 1.5, height: 1.5)
        let visible = CGRect(x: 20, y: 30, width: 800, height: 500)
        XCTAssertEqual(saved.restored(in: visible), visible)
    }

    func testRollingStoreUpdatesOnlyChangedContentAndPurgesBlockedTabs() throws {
        let db = try SnapshotStore()
        var project = ProjectSnapshot(root: "/tmp/example", lastActive: Date(timeIntervalSince1970: 20))
        let tab = SavedTab(title: "Secrets", url: try XCTUnwrap(URL(string: "https://blocked.test")))
        let window = SavedWindow(bundleID: "editor", title: "doc", path: "/tmp/example/f", frame: nil)
        project.windows.append(window)
        XCTAssertTrue(try db.saveIfChanged(project))
        project.lastActive = Date(timeIntervalSince1970: 50)
        XCTAssertFalse(try db.saveIfChanged(project))
        project.tabs.append(tab)
        XCTAssertTrue(try db.saveIfChanged(project))
        XCTAssertEqual(try db.all(), [project])
        try db.purge(CaptureBlocklist(domains: ["blocked.test"]))
        XCTAssertEqual(try db.all().first?.windows, [window])
        XCTAssertEqual(try db.all().first?.tabs, [])
        try db.clear()
        XCTAssertTrue(try db.all().isEmpty)
    }

    func testGitFindsNestedFileAndScpRemote() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let call: ([String]) throws -> Void = { args in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", temp.path] + args
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        try call(["init", "-q"])
        try call(["remote", "add", "origin", "git@github.com:org/example.git"])
        let nested = temp.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let file = nested.appendingPathComponent("file.txt")
        try Data().write(to: file)
        XCTAssertEqual(GitProject.root(for: file.path), temp.resolvingSymlinksInPath().path)
        XCTAssertEqual(GitProject.remote(for: temp.path)?.absoluteString, "https://github.com/org/example.git")
    }
}
