import Foundation
import XCTest
import WorkspaceCore

final class RestoreRunGateTests: XCTestCase {
    func testPrivacyChangeInvalidatesAnInFlightRestoreButNotTheNextRestore() {
        var gate = RestoreRunGate()
        let beforeChange = gate.issue()
        XCTAssertTrue(gate.isCurrent(beforeChange))
        gate.invalidate()
        XCTAssertFalse(gate.isCurrent(beforeChange))

        let afterChange = gate.issue()
        XCTAssertTrue(gate.isCurrent(afterChange))
        XCTAssertFalse(gate.isCurrent(beforeChange))
    }

    func testSuggestionOnlyReturnsTheCurrentSnapshotForTheStillActiveProject() {
        var gate = RestoreRunGate()
        let root = "/fixture/active"
        let ticket = gate.issue()
        let tab = SavedTab(title: "Current", url: URL(string: "https://example.test/current")!)
        let updated = ProjectSnapshot(root: root, tabs: [tab])
        XCTAssertEqual(gate.suggestedSnapshot(ticket: ticket, expectedRoot: root, activeRoot: root,
                       current: updated, suggestionsEnabled: true)?.tabs, [tab])
        XCTAssertNil(gate.suggestedSnapshot(ticket: ticket, expectedRoot: root, activeRoot: "/fixture/other",
                      current: updated, suggestionsEnabled: true))
        XCTAssertNil(gate.suggestedSnapshot(ticket: ticket, expectedRoot: root, activeRoot: root,
                      current: nil, suggestionsEnabled: true))
        XCTAssertNil(gate.suggestedSnapshot(ticket: ticket, expectedRoot: root, activeRoot: root,
                      current: updated, suggestionsEnabled: false))

        gate.invalidate()
        XCTAssertNil(gate.suggestedSnapshot(ticket: ticket, expectedRoot: root, activeRoot: root,
                      current: updated, suggestionsEnabled: true))
    }
}
