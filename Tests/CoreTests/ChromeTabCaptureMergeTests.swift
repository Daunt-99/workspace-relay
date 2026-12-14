import Foundation
import XCTest
import WorkspaceCore

final class ChromeTabCaptureMergeTests: XCTestCase {
    private func tab(_ host: String) -> SavedTab {
        SavedTab(title: host, url: URL(string: "https://\(host)/")!, frame: nil, windowID: nil)
    }

    func testCompleteEmptyClearsButUnavailableAndPartialPreserve() {
        let saved = tab("saved.test")
        let fresh = tab("fresh.test")
        for complete in [false, true] {
            let result = ChromeTabCaptureMerge.tabsForObservedProject(
                previous: [saved], attributed: [], complete: complete,
                eligibleTabCount: 0, blocklist: CaptureBlocklist()
            )
            XCTAssertEqual(result, complete ? [] : [saved])
        }
        XCTAssertEqual(ChromeTabCaptureMerge.tabsForObservedProject(
            previous: [saved], attributed: [fresh], complete: false,
            eligibleTabCount: 1, blocklist: CaptureBlocklist()
        ), [saved])
    }

    func testSuccessfulAttributionReplacesButUnassignedTabsAreInconclusive() {
        let saved = tab("saved.test")
        let fresh = tab("fresh.test")
        XCTAssertEqual(ChromeTabCaptureMerge.tabsForObservedProject(
            previous: [saved], attributed: [], complete: true,
            eligibleTabCount: 1, blocklist: CaptureBlocklist()
        ), [saved])
        XCTAssertEqual(ChromeTabCaptureMerge.tabsForObservedProject(
            previous: [saved], attributed: [fresh], complete: true,
            eligibleTabCount: 1, blocklist: CaptureBlocklist()
        ), [fresh])
    }

    func testUnavailableNeverKeepsExcludedDomainsOrChrome() {
        let saved = tab("allowed.test")
        let excluded = tab("private.blocked.test")
        XCTAssertEqual(ChromeTabCaptureMerge.tabsForObservedProject(
            previous: [saved, excluded], attributed: [], complete: false,
            eligibleTabCount: 0, blocklist: CaptureBlocklist(domains: ["blocked.test"])
        ), [saved])
        XCTAssertEqual(ChromeTabCaptureMerge.tabsForObservedProject(
            previous: [saved], attributed: [], complete: false, eligibleTabCount: 0,
            blocklist: CaptureBlocklist(apps: [CaptureBlocklist.chrome])
        ), [])
    }
}
