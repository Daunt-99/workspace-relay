import Foundation
import XCTest
import WorkspaceCore

final class RestorePreflightTests: XCTestCase {
    private let editor = "com.microsoft.VSCode"

    func testEmptyOrFullyExcludedWorkspaceHasNoActionableSnapshot() {
        let root = "/fixture/repo"
        let empty = RestorePreflight(ProjectSnapshot(root: root), blocklist: CaptureBlocklist(),
                                     supportedWindowApps: [editor])
        XCTAssertNil(empty.actionableSnapshot)
        XCTAssertFalse(empty.hasUnsupportedWindows)

        let saved = ProjectSnapshot(root: root, windows: [window(editor), window("unknown.app")], tabs: [tab("blocked.test")])
        let excluded = RestorePreflight(saved,
                                        blocklist: CaptureBlocklist(apps: [editor, "unknown.app"], domains: ["blocked.test"]),
                                        supportedWindowApps: [editor])
        XCTAssertNil(excluded.actionableSnapshot)
        XCTAssertFalse(excluded.hasUnsupportedWindows)
    }

    func testUnsupportedOnlyIsAnExplicitNoOp() {
        let saved = ProjectSnapshot(root: "/fixture/repo", windows: [window("unknown.app")])
        let result = RestorePreflight(saved, blocklist: CaptureBlocklist(), supportedWindowApps: [editor])
        XCTAssertNil(result.actionableSnapshot)
        XCTAssertTrue(result.hasUnsupportedWindows)
    }

    func testMixedWorkspaceKeepsSupportedWindowsAndAllowedBrowserTabs() {
        let saved = ProjectSnapshot(root: "/fixture/repo", windows: [window(editor), window("unknown.app")],
                                    tabs: [tab("allowed.test"), tab("blocked.test")])
        let result = RestorePreflight(saved, blocklist: CaptureBlocklist(domains: ["blocked.test"]),
                                      supportedWindowApps: [editor])
        XCTAssertTrue(result.hasUnsupportedWindows)
        XCTAssertEqual(result.actionableSnapshot?.windows, [window(editor)])
        XCTAssertEqual(result.actionableSnapshot?.tabs, [tab("allowed.test")])
    }

    private func window(_ app: String) -> SavedWindow {
        SavedWindow(bundleID: app, title: "fixture", path: "/fixture/repo", frame: nil)
    }

    private func tab(_ host: String) -> SavedTab {
        SavedTab(title: host, url: URL(string: "https://\(host)/")!)
    }
}
