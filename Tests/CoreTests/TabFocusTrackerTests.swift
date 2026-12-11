import Foundation
import XCTest
import WorkspaceCore

final class TabFocusTrackerTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 100)

    func testNewURLGetsMeasuredOverlapAndOldTabsAreNotClaimed() throws {
        let old = try XCTUnwrap(URL(string: "https://old.test"))
        let local = try XCTUnwrap(URL(string: "http://localhost:3000"))
        var tracker = TabFocusTracker()
        tracker.observe(urls: [old], focusedProject: "/a", at: origin)
        tracker.observe(urls: [old, local], focusedProject: "/a", at: origin.addingTimeInterval(90))
        XCTAssertEqual(tracker.seconds(for: local, project: "/a"), 0)
        XCTAssertTrue(tracker.localPorts(for: "/a").isEmpty)
        tracker.observe(urls: [old, local], focusedProject: "/a", at: origin.addingTimeInterval(100))
        XCTAssertEqual(tracker.seconds(for: local, project: "/a"), 10)
        XCTAssertEqual(tracker.localPorts(for: "/a"), [3000])
        XCTAssertEqual(tracker.seconds(for: old, project: "/a"), 0)
    }

    func testFocusChangesAndLongGapsDoNotAccumulateTime() throws {
        let url = try XCTUnwrap(URL(string: "http://localhost:5173"))
        var tracker = TabFocusTracker()
        tracker.observe(urls: [], focusedProject: "/a", at: origin)
        tracker.observe(urls: [url], focusedProject: "/a", at: origin.addingTimeInterval(2))
        tracker.observe(urls: [url], focusedProject: "/b", at: origin.addingTimeInterval(4))
        tracker.observe(urls: [url], focusedProject: "/a", at: origin.addingTimeInterval(10))
        tracker.observe(urls: [url], focusedProject: "/a", at: origin.addingTimeInterval(50))
        XCTAssertEqual(tracker.seconds(for: url, project: "/a"), 0)
        XCTAssertEqual(tracker.seconds(for: url, project: "/b"), 0)
    }

    func testClosedTabRetiresEvidenceAndLearnedPort() throws {
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:8000"))
        var tracker = TabFocusTracker()
        tracker.observe(urls: [], focusedProject: "/a", at: origin)
        tracker.observe(urls: [url], focusedProject: "/a", at: origin.addingTimeInterval(1))
        tracker.observe(urls: [url], focusedProject: "/a", at: origin.addingTimeInterval(11))
        XCTAssertEqual(tracker.localPorts(for: "/a"), [8000])
        tracker.observe(urls: [], focusedProject: nil, at: origin.addingTimeInterval(12))
        XCTAssertTrue(tracker.localPorts(for: "/a").isEmpty)
        XCTAssertEqual(tracker.seconds(for: url, project: "/a"), 0)
    }
}
