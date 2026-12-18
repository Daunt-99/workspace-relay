import Foundation
import XCTest
import WorkspaceCore

final class RestoreReuseTests: XCTestCase {
    func testSkipsOpenURLWithoutLosingOrderOrDistinctPaths() throws {
        let a = try XCTUnwrap(URL(string: "https://example.test/a"))
        let b = try XCTUnwrap(URL(string: "https://example.test/b"))
        let c = try XCTUnwrap(URL(string: "https://example.test/a?view=preview"))
        let tabs = [SavedTab(title: "a", url: a), SavedTab(title: "b", url: b), SavedTab(title: "preview", url: c)]
        XCTAssertEqual(RestoreReuse.missingTabs(tabs, openURLs: [a]).map(\.url), [b, c])
        XCTAssertTrue(RestoreReuse.missingTabs(tabs, openURLs: [a, b, c]).isEmpty)
    }

    func testChromeRestoreDefersOnIncompleteObservationButNotVerifiedEmpty() throws {
        let url = try XCTUnwrap(URL(string: "https://example.test/tab"))
        let saved = [SavedTab(title: "fixture", url: url)]
        XCTAssertNil(RestoreReuse.chromeTabsToOpen(saved, verifiedOpenURLs: nil))
        XCTAssertEqual(RestoreReuse.chromeTabsToOpen(saved, verifiedOpenURLs: []), saved)
        XCTAssertEqual(RestoreReuse.chromeTabsToOpen(saved, verifiedOpenURLs: [url]), [])
        XCTAssertEqual(RestoreReuse.chromeTabsToOpen([], verifiedOpenURLs: nil), [])
    }

    func testPartialTerminalEvidenceCannotProveWindowTitleUniqueness() {
        let path = "/fixture/repo"
        let matching = TerminalSessionEvidence(directory: path, windowTitle: "Shell", isSelected: true)
        let partial = TerminalCaptureOutcome(sessions: [matching], reportedWindows: 2, rawSessionCount: 1,
                                             hadReadFailure: true)
        let complete = TerminalCaptureOutcome(sessions: [matching], reportedWindows: 1, rawSessionCount: 1,
                                              hadReadFailure: false)
        XCTAssertNil(RestoreReuse.terminalPlacementTitle(directory: path, preferredTitle: "Shell", capture: partial))
        XCTAssertNil(RestoreReuse.terminalPlacementTitle(directory: path, preferredTitle: "Shell", capture: .unavailable))
        XCTAssertEqual(RestoreReuse.terminalPlacementTitle(directory: path, preferredTitle: "Shell", capture: complete),
                       "Shell")
    }

    func testIncompleteTerminalReadProvesPresenceButNotAbsence() {
        let observed = Set([RestoreReuse.directoryKey("/fixture/repo")])
        XCTAssertEqual(RestoreReuse.terminalOpenDecision(directory: "/fixture/repo/",
                                                        observedOpenDirectories: observed, complete: false), .reuse)
        XCTAssertEqual(RestoreReuse.terminalOpenDecision(directory: "/fixture/another",
                                                        observedOpenDirectories: observed, complete: false), .deferOpen)
        XCTAssertEqual(RestoreReuse.terminalOpenDecision(directory: "/fixture/another",
                                                        observedOpenDirectories: [], complete: true), .open)
    }

    func testEquivalentDirectoryPathsHaveTheSameKey() {
        XCTAssertEqual(RestoreReuse.directoryKey("/tmp/example/repo/"), RestoreReuse.directoryKey("/tmp/example/repo"))
    }
}
