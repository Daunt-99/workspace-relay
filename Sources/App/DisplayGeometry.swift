import AppKit
import WorkspaceCore

@MainActor
enum DisplayGeometry {
    private static func id(_ screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    private static func axVisible(_ screen: NSScreen) -> CGRect {
        let v = screen.visibleFrame
        let top = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        return CGRect(x: v.minX, y: top - v.maxY, width: v.width, height: v.height)
    }

    static func capture(_ frame: CGRect?) -> RelativeFrame? {
        guard let frame, frame.width > 0, frame.height > 0,
              let screen = NSScreen.screens.max(by: {
                  overlap(frame, axVisible($0)) < overlap(frame, axVisible($1))
              }) else { return nil }
        let v = axVisible(screen)
        guard v.width > 0, v.height > 0 else { return nil }
        return RelativeFrame(displayID: id(screen), x: (frame.minX-v.minX)/v.width,
                             y: (frame.minY-v.minY)/v.height, width: frame.width/v.width,
                             height: frame.height/v.height)
    }

    static func restore(_ relative: RelativeFrame?) -> CGRect? {
        guard let relative, let screen = NSScreen.screens.first(where: { id($0) == relative.displayID })
                ?? NSScreen.screens.first else { return nil }
        return relative.restored(in: axVisible(screen))
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let rect = a.intersection(b)
        return rect.isNull ? 0 : rect.width * rect.height
    }
}
