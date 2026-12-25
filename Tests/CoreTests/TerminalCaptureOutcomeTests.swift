import XCTest
import WorkspaceCore

final class TerminalCaptureOutcomeTests: XCTestCase {
    private let terminal = "com.apple.Terminal"
    private let editor = "editor"

    func testCompleteEmptyIsNotTheSameAsUnavailableOrPartial() {
        let parsed = TerminalSessionEvidence(directory: "/fixture/project", windowTitle: "terminal", isSelected: true)
        XCTAssertFalse(TerminalCaptureOutcome.unavailable.isComplete)
        XCTAssertTrue(TerminalCaptureOutcome(sessions: [], reportedWindows: 0, rawSessionCount: 0,
                                             hadReadFailure: false).isComplete)
        XCTAssertFalse(TerminalCaptureOutcome(sessions: [], reportedWindows: 1, rawSessionCount: 0,
                                              hadReadFailure: false).isComplete)
        XCTAssertFalse(TerminalCaptureOutcome(sessions: [parsed], reportedWindows: 1, rawSessionCount: 2,
                                              hadReadFailure: false).isComplete)
        XCTAssertFalse(TerminalCaptureOutcome(sessions: [parsed], reportedWindows: 1, rawSessionCount: 1,
                                              hadReadFailure: true).isComplete)
        XCTAssertTrue(TerminalCaptureOutcome(sessions: [parsed], reportedWindows: 1, rawSessionCount: 1,
                                             hadReadFailure: false).isComplete)
    }

    func testIncompleteCaptureRetainsPriorTerminalContextButNotExcludedApps() {
        let previouslySaved = window(app: terminal, path: "/fixture/project/old")
        let newTerminal = window(app: terminal, path: "/fixture/project/new")
        let currentEditor = window(app: editor, path: "/fixture/project/file")
        let previous = [previouslySaved]

        let retained = WindowCaptureMerge.keepingUnobservedWindows(
            observed: [currentEditor, newTerminal], previous: previous, runningApps: [editor, terminal],
            incompleteApps: [terminal], blocklist: CaptureBlocklist()
        )
        XCTAssertTrue(retained.contains(previouslySaved))
        XCTAssertTrue(retained.contains(newTerminal))

        let excluded = WindowCaptureMerge.keepingUnobservedWindows(
            observed: [currentEditor, newTerminal], previous: previous, runningApps: [editor, terminal],
            incompleteApps: [terminal], blocklist: CaptureBlocklist(apps: ["COM.APPLE.TERMINAL"])
        )
        XCTAssertEqual(excluded, [currentEditor])
    }

    func testObservedEmptyReplacesOnlyTheRunningTerminalSlice() {
        let previouslySaved = window(app: terminal, path: "/fixture/project/closed")
        let untouched = window(app: "another-app", path: "/fixture/project/saved")
        let current = window(app: editor, path: "/fixture/project/document")
        let result = WindowCaptureMerge.keepingUnobservedWindows(
            observed: [current], previous: [previouslySaved, untouched],
            runningApps: [editor, terminal], incompleteApps: [], blocklist: CaptureBlocklist()
        )
        XCTAssertFalse(result.contains(previouslySaved))
        XCTAssertTrue(result.contains(untouched))
        XCTAssertTrue(result.contains(current))
    }

    func testPartialReadPrefersARefreshedFrameToDuplicateWindowMetadata() {
        let old = window(app: terminal, path: "/fixture/project/open")
        var refreshed = old
        refreshed.frame = .init(displayID: 7, x: 0, y: 0, width: 1, height: 1)
        let result = WindowCaptureMerge.keepingUnobservedWindows(
            observed: [refreshed], previous: [old], runningApps: [terminal],
            incompleteApps: [terminal], blocklist: CaptureBlocklist()
        )
        XCTAssertEqual(result, [refreshed])
    }

    private func window(app: String, path: String) -> SavedWindow {
        SavedWindow(bundleID: app, title: "synthetic window", path: path, frame: nil)
    }
}
