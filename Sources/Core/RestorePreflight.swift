public struct RestorePreflight {
    public let actionableSnapshot: ProjectSnapshot?
    public let hasUnsupportedWindows: Bool

    public init(_ original: ProjectSnapshot, blocklist: CaptureBlocklist, supportedWindowApps: Set<String>) {
        var snapshot = blocklist.filtered(original)
        let allowedWindowCount = snapshot.windows.count
        snapshot.windows.removeAll { !supportedWindowApps.contains($0.bundleID) }
        hasUnsupportedWindows = snapshot.windows.count != allowedWindowCount
        actionableSnapshot = snapshot.windows.isEmpty && snapshot.tabs.isEmpty ? nil : snapshot
    }
}
