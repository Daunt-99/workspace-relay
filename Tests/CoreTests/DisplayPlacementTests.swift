import XCTest
import CoreGraphics
import WorkspaceCore

final class DisplayPlacementTests: XCTestCase {
    private let primary = DisplayPlacement.Display(id: 1, visible: CGRect(x: 0, y: 0, width: 1000, height: 800))
    private let left = DisplayPlacement.Display(id: 2, visible: CGRect(x: -1000, y: 0, width: 1000, height: 800))

    func testNearestDisplayWinsWhenWindowDoesNotOverlapAnyDisplay() {
        let window = CGRect(x: -1250, y: 100, width: 150, height: 200)
        let capture = DisplayPlacement.capture(window, displays: [primary, left])
        XCTAssertEqual(capture?.displayID, left.id)
        XCTAssertEqual(capture?.restored(in: left.visible).minX, left.visible.minX)
    }

    func testNearestDisplayStillWinsWhenSquaredGapsOverflow() {
        let nearer = DisplayPlacement.Display(id: 3, visible: CGRect(x: 5e159, y: 0, width: 1e150, height: 800))
        let window = CGRect(x: 1e160, y: 100, width: 1e150, height: 200)

        XCTAssertEqual(DisplayPlacement.capture(window, displays: [primary, nearer])?.displayID, nearer.id)
    }

    func testOverlapWinsAndPrimaryBreaksEqualOverlap() {
        let window = CGRect(x: -300, y: 100, width: 400, height: 200)
        XCTAssertEqual(DisplayPlacement.capture(window, displays: [primary, left])?.displayID, left.id)
        let tied = CGRect(x: -200, y: 100, width: 400, height: 200)
        XCTAssertEqual(DisplayPlacement.capture(tied, displays: [primary, left])?.displayID, primary.id)
    }

    func testRestoreSkipsUnavailableSavedDisplayAndInvalidFallbacks() {
        let saved = RelativeFrame(displayID: left.id, x: -0.2, y: 0.25, width: 0.4, height: 0.5)
        let unavailable = DisplayPlacement.Display(id: left.id, visible: .zero)
        XCTAssertEqual(DisplayPlacement.restore(saved, displays: [unavailable, primary]),
                       CGRect(x: 0, y: 200, width: 400, height: 400))
        XCTAssertEqual(DisplayPlacement.restore(saved, displays: [primary, left]),
                       CGRect(x: -1000, y: 200, width: 400, height: 400))
        XCTAssertNil(DisplayPlacement.restore(saved, displays: [unavailable]))
    }

    func testRestoreRejectsMalformedSavedGeometryWithoutMovingWindows() {
        var saved = RelativeFrame(displayID: primary.id, x: .nan, y: 0, width: 0.4, height: 0.5)
        XCTAssertNil(DisplayPlacement.restore(saved, displays: [primary]))
        saved.x = 0
        saved.width = -0.4
        XCTAssertNil(DisplayPlacement.restore(saved, displays: [primary]))
    }

    func testNegativeRawDimensionsAreNotSilentlyStandardized() {
        let backwardsWidth = CGRect(x: 100, y: 100, width: -50, height: 100)
        let backwardsHeight = CGRect(x: 100, y: 100, width: 50, height: -100)
        XCTAssertNil(DisplayPlacement.capture(backwardsWidth, displays: [primary]))
        XCTAssertNil(DisplayPlacement.capture(backwardsHeight, displays: [primary]))

        let malformed = DisplayPlacement.Display(id: left.id, visible: backwardsWidth)
        let saved = RelativeFrame(displayID: left.id, x: 0, y: 0, width: 0.4, height: 0.5)
        XCTAssertEqual(DisplayPlacement.restore(saved, displays: [malformed, primary]),
                       CGRect(x: 0, y: 0, width: 400, height: 400))
    }

    func testCaptureSkipsDisplayThatCannotRepresentRelativeCoordinates() {
        let tiny = DisplayPlacement.Display(id: 3, visible: CGRect(x: 0, y: 0, width: 1e-310, height: 100))
        let fallback = DisplayPlacement.Display(id: 4, visible: CGRect(x: -2000, y: 0, width: 800, height: 600))
        let window = CGRect(x: 200, y: 10, width: 300, height: 200)
        XCTAssertNil(DisplayPlacement.capture(window, displays: [tiny]))
        XCTAssertEqual(DisplayPlacement.capture(window, displays: [tiny, fallback])?.displayID, fallback.id)
    }

    func testRestoreTriesAnotherDisplayWhenWindowBoundsCollapse() {
        let distant = DisplayPlacement.Display(id: 3, visible: CGRect(x: 1e19, y: 0, width: 4096, height: 800))
        let saved = RelativeFrame(displayID: distant.id, x: 0, y: 0, width: 0.01, height: 0.5)

        XCTAssertNil(DisplayPlacement.restore(saved, displays: [distant]))
        XCTAssertEqual(DisplayPlacement.restore(saved, displays: [distant, primary]),
                       CGRect(x: 0, y: 0, width: 240, height: 400))
    }

    func testUnknownSavedDisplayIDFallsBackInDisplayOrder() {
        let unidentified = DisplayPlacement.Display(id: 0, visible: left.visible)
        let saved = RelativeFrame(displayID: 0, x: 0.1, y: 0.25, width: 0.4, height: 0.5)
        XCTAssertEqual(DisplayPlacement.restore(saved, displays: [primary, unidentified]),
                       CGRect(x: 100, y: 200, width: 400, height: 400))
        XCTAssertEqual(DisplayPlacement.restore(saved, displays: [unidentified]),
                       CGRect(x: -900, y: 200, width: 400, height: 400))
    }

    func testRestoreTriesAllMatchingDisplaysBeforeFallback() {
        let distant = DisplayPlacement.Display(id: left.id, visible: CGRect(x: 1e19, y: 0, width: 4096, height: 800))
        let saved = RelativeFrame(displayID: left.id, x: 0, y: 0, width: 0.01, height: 0.5)

        XCTAssertEqual(DisplayPlacement.restore(saved, displays: [primary, distant, left]),
                       CGRect(x: -1000, y: 0, width: 240, height: 400))
    }

    func testInvalidGeometryDoesNotCreateSnapshotFrames() {
        XCTAssertNil(DisplayPlacement.capture(.infinite, displays: [primary]))
        XCTAssertNil(DisplayPlacement.capture(.zero, displays: [primary]))
        XCTAssertNil(DisplayPlacement.capture(primary.visible, displays: [.init(id: 1, visible: .zero)]))
    }
}
