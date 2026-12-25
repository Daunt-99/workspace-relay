import XCTest
import WorkspaceCore

final class EditorWindowCaptureMergeTests: XCTestCase {
    private let code = "com.microsoft.VSCode"
    private let cursor = "com.todesktop.230313mzl4w4u92"
    private let terminal = "com.apple.Terminal"

    func testFailedEditorReadPreservesOnlyThatEditorsPreviousRows() {
        let savedCode = window(code, "old.swift")
        let savedCursor = window(cursor, "closed.swift")
        let currentTerminal = window(terminal, "shell")
        let retained = WindowCaptureMerge.keepingUnobservedWindows(
            observed: [currentTerminal], previous: [savedCode, savedCursor],
            runningApps: [code, cursor, terminal], incompleteApps: [code],
            blocklist: CaptureBlocklist()
        )
        XCTAssertEqual(Set(retained.map(\.path)), Set([savedCode.path, currentTerminal.path]))
    }

    func testCompleteEmptyEditorReadClearsStaleRows() {
        let currentTerminal = window(terminal, "shell")
        let result = WindowCaptureMerge.keepingUnobservedWindows(
            observed: [currentTerminal], previous: [window(code, "closed.swift")],
            runningApps: [code, terminal], incompleteApps: [], blocklist: CaptureBlocklist()
        )
        XCTAssertEqual(result, [currentTerminal])
    }

    func testPartialEditorReadKeepsFreshRowsButNeverAnExcludedApp() {
        let savedCode = window(code, "old.swift")
        let newCode = window(code, "new.swift")
        let currentTerminal = window(terminal, "shell")
        let retained = WindowCaptureMerge.keepingUnobservedWindows(
            observed: [currentTerminal, newCode], previous: [savedCode],
            runningApps: [code, terminal], incompleteApps: [code], blocklist: CaptureBlocklist()
        )
        XCTAssertEqual(Set(retained.map(\.path)), Set([currentTerminal.path, newCode.path, savedCode.path]))
        let excluded = WindowCaptureMerge.keepingUnobservedWindows(
            observed: [currentTerminal, newCode], previous: [savedCode],
            runningApps: [code, terminal], incompleteApps: [code], blocklist: CaptureBlocklist(apps: [code])
        )
        XCTAssertEqual(excluded, [currentTerminal])
    }

    private func window(_ app: String, _ filename: String) -> SavedWindow {
        SavedWindow(bundleID: app, title: filename, path: "/fixture/project/\(filename)", frame: nil)
    }
}
