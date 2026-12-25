import Foundation
import XCTest
import WorkspaceCore

final class SnapshotDebounceTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 10_000)

    func testWaitsForQuietAfterLastChange() {
        var debounce = SnapshotDebounce(at: start)
        debounce.recordChange(at: start.addingTimeInterval(20))
        XCTAssertFalse(debounce.ready(at: start.addingTimeInterval(49), quietSeconds: 30))
        XCTAssertTrue(debounce.ready(at: start.addingTimeInterval(50), quietSeconds: 30))
    }

    func testContinuousChangesCannotStarveFirstWrite() {
        var debounce = SnapshotDebounce(at: start)
        for seconds in stride(from: 10.0, through: 80.0, by: 10.0) {
            let sample = start.addingTimeInterval(seconds)
            debounce.recordChange(at: sample)
            XCTAssertFalse(debounce.ready(at: sample, quietSeconds: 30))
        }
        let finalSample = start.addingTimeInterval(90)
        debounce.recordChange(at: finalSample)
        XCTAssertTrue(debounce.ready(at: finalSample, quietSeconds: 30))
    }

    func testBackwardClockChangeStartsANewWindow() {
        var debounce = SnapshotDebounce(at: start)
        let reset = start.addingTimeInterval(-60)
        debounce.recordChange(at: reset)
        XCTAssertFalse(debounce.ready(at: reset.addingTimeInterval(29), quietSeconds: 30))
        XCTAssertTrue(debounce.ready(at: reset.addingTimeInterval(30), quietSeconds: 30))
    }
}
