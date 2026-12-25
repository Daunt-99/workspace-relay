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
        guard let frame else { return nil }
        let displays = NSScreen.screens.map { DisplayPlacement.Display(id: id($0), visible: axVisible($0)) }
        return DisplayPlacement.capture(frame, displays: displays)
    }

    static func restore(_ relative: RelativeFrame?) -> CGRect? {
        guard let relative else { return nil }
        let displays = NSScreen.screens.map { DisplayPlacement.Display(id: id($0), visible: axVisible($0)) }
        return DisplayPlacement.restore(relative, displays: displays)
    }

}
