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

    func testEquivalentDirectoryPathsHaveTheSameKey() {
        XCTAssertEqual(RestoreReuse.directoryKey("/tmp/example/repo/"), RestoreReuse.directoryKey("/tmp/example/repo"))
    }
}
