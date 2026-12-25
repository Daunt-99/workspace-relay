/// The usable portion of a terminal probe and whether it can replace older data.
public struct TerminalCaptureOutcome {
    public let sessions: [TerminalSessionEvidence]
    public let isComplete: Bool

    public static let unavailable = Self(sessions: [], reportedWindows: nil,
                                         rawSessionCount: 0, hadReadFailure: true)

    public init(sessions: [TerminalSessionEvidence], reportedWindows: Int?,
                rawSessionCount: Int, hadReadFailure: Bool) {
        self.sessions = sessions
        // A complete empty result has a positively observed count of zero.
        // At least one row is expected for every reported terminal window.
        if let reportedWindows, reportedWindows >= 0 {
            isComplete = !hadReadFailure && sessions.count == rawSessionCount
                && (reportedWindows == 0 ? rawSessionCount == 0 : rawSessionCount >= reportedWindows)
        } else {
            isComplete = false
        }
    }
}

public enum WindowCaptureMerge {
    /// Preserve prior context only for an unavailable app or partial read.
    /// Current observations win when they describe the same saved window.
    public static func keepingUnobservedWindows(
        observed: [SavedWindow], previous: [SavedWindow], runningApps: Set<String>,
        incompleteApps: Set<String>, blocklist: CaptureBlocklist
    ) -> [SavedWindow] {
        var result = observed.filter { blocklist.allows(app: $0.bundleID) }
        for saved in previous where blocklist.allows(app: saved.bundleID)
            && (!runningApps.contains(saved.bundleID) || incompleteApps.contains(saved.bundleID)) {
            if !result.contains(where: {
                $0.bundleID == saved.bundleID && $0.path == saved.path && $0.title == saved.title
            }) {
                result.append(saved)
            }
        }
        return result.sorted { ($0.bundleID, $0.path, $0.title) < ($1.bundleID, $1.path, $1.title) }
    }
}
