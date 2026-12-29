import CoreGraphics
import Foundation

public enum DisplayPlacement {
    public struct Display {
        public let id: UInt32
        public let visible: CGRect

        public init(id: UInt32, visible: CGRect) {
            self.id = id
            self.visible = visible
        }
    }

    /// Displays are ordered with the primary display first. Prefer the most overlap,
    /// then the nearest visible rectangle if the window is completely off screen.
    public static func capture(_ frame: CGRect, displays: [Display]) -> RelativeFrame? {
        guard usable(frame) else { return nil }
        var best: RelativeFrame?
        var bestOverlap: CGFloat = -1
        var bestGap: CGFloat = .infinity
        for display in displays where usable(display.visible) {
            let v = display.visible
            let x = (frame.minX - v.minX) / v.width
            let y = (frame.minY - v.minY) / v.height
            let width = frame.width / v.width
            let height = frame.height / v.height
            guard [x, y, width, height].allSatisfy(\.isFinite),
                  width > 0, height > 0 else { continue }
            let intersection = frame.intersection(v)
            let overlap = intersection.isNull ? 0 : intersection.width * intersection.height
            let dx = max(0, frame.minX - v.maxX, v.minX - frame.maxX)
            let dy = max(0, frame.minY - v.maxY, v.minY - frame.maxY)
            let gap = hypot(dx, dy)
            if overlap > bestOverlap || (overlap == 0 && bestOverlap == 0 && gap < bestGap) {
                best = RelativeFrame(displayID: display.id, x: x, y: y, width: width, height: height)
                bestOverlap = overlap
                bestGap = gap
            }
        }
        return best
    }

    /// Restore onto the saved display when usable; otherwise choose the first usable display.
    public static func restore(_ relative: RelativeFrame, displays: [Display]) -> CGRect? {
        guard [relative.x, relative.y, relative.width, relative.height].allSatisfy(\.isFinite),
              relative.width > 0, relative.height > 0 else { return nil }
        let available = displays.filter { usable($0.visible) }
        // Zero is the app's sentinel for an unavailable display identifier.
        if relative.displayID != 0 {
            for display in available where display.id == relative.displayID {
                let frame = relative.restored(in: display.visible)
                if usable(frame) { return frame }
            }
        }
        for display in available where relative.displayID == 0 || display.id != relative.displayID {
            let frame = relative.restored(in: display.visible)
            if usable(frame) { return frame }
        }
        return nil
    }

    private static func usable(_ rect: CGRect) -> Bool {
        !rect.isInfinite && !rect.isNull && rect.size.width > 0 && rect.size.height > 0
            && rect.maxX > rect.minX && rect.maxY > rect.minY
            && [rect.minX, rect.minY, rect.maxX, rect.maxY, rect.width, rect.height].allSatisfy(\.isFinite)
    }
}
