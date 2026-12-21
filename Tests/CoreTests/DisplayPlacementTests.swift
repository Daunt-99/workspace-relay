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

    func testOverlapWinsAndPrimaryBreaksEqualOverlap() {
        let window = CGRect(x: -300, y: 100, width: 400, height: 200)
        XCTAssertEqual(DisplayPlacement.capture(window, displays: [primary, left])?.displayID, left.id)
        let tied = CGRect(x: -200, y: 100, width: 400, height: 200)
        XCTAssertEqual(DisplayPlacement.capture(tied, displays: [primary, left])?.displayID, primary.id)
    }

    func testInvalidGeometryDoesNotCreateSnapshotFrames() {
        XCTAssertNil(DisplayPlacement.capture(.infinite, displays: [primary]))
        XCTAssertNil(DisplayPlacement.capture(.zero, displays: [primary]))
        XCTAssertNil(DisplayPlacement.capture(primary.visible, displays: [.init(id: 1, visible: .zero)]))
    }
}
