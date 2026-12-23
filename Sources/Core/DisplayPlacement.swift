import CoreGraphics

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
        var best: Display?
        var bestOverlap: CGFloat = -1
        var bestGap: CGFloat = .infinity
        for display in displays where usable(display.visible) {
            let v = display.visible
            let intersection = frame.intersection(v)
            let overlap = intersection.isNull ? 0 : intersection.width * intersection.height
            let dx = max(0, frame.minX - v.maxX, v.minX - frame.maxX)
            let dy = max(0, frame.minY - v.maxY, v.minY - frame.maxY)
            let gap = dx * dx + dy * dy
            if overlap > bestOverlap || (overlap == 0 && bestOverlap == 0 && gap < bestGap) {
                best = display
                bestOverlap = overlap
                bestGap = gap
            }
        }
        guard let best else { return nil }
        let v = best.visible
        let values = [(frame.minX - v.minX) / v.width, (frame.minY - v.minY) / v.height,
                      frame.width / v.width, frame.height / v.height]
        guard values.allSatisfy(\.isFinite) else { return nil }
        return RelativeFrame(displayID: best.id, x: values[0], y: values[1], width: values[2], height: values[3])
    }

    /// Restore onto the saved display when usable; otherwise choose the first usable display.
    public static func restore(_ relative: RelativeFrame, displays: [Display]) -> CGRect? {
        guard [relative.x, relative.y, relative.width, relative.height].allSatisfy(\.isFinite),
              relative.width > 0, relative.height > 0 else { return nil }
        let available = displays.filter { usable($0.visible) }
        guard let display = available.first(where: { $0.id == relative.displayID })
                ?? available.first else { return nil }
        let frame = relative.restored(in: display.visible)
        return usable(frame) ? frame : nil
    }

    private static func usable(_ rect: CGRect) -> Bool {
        !rect.isInfinite && !rect.isNull && rect.size.width > 0 && rect.size.height > 0
            && [rect.minX, rect.minY, rect.maxX, rect.maxY, rect.width, rect.height].allSatisfy(\.isFinite)
    }
}
