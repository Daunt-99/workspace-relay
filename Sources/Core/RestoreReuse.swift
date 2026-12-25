import Foundation

public struct TerminalRestoreTarget {
    public let directory: String
    public let usedProjectRootFallback: Bool
}

public struct TerminalSessionEvidence {
    public let directory: String
    public let windowTitle: String
    public let isSelected: Bool

    public init(directory: String, windowTitle: String, isSelected: Bool) {
        self.directory = directory
        self.windowTitle = windowTitle
        self.isSelected = isSelected
    }
}

public enum RestoreReuse {
    /// Only skip URLs already open before this restore. Keep the saved ordering
    /// and let the caller decide how to group the remaining tabs.
    public static func missingTabs(_ saved: [SavedTab], openURLs: Set<URL>) -> [SavedTab] {
        saved.filter { !openURLs.contains($0.url) }
    }

    /// A running browser's incomplete tab list is not proof that a tab is absent.
    /// Pass an empty set for a stopped browser or a successfully observed empty list.
    public static func chromeTabsToOpen(_ saved: [SavedTab], verifiedOpenURLs: Set<URL>?) -> [SavedTab]? {
        if saved.isEmpty { return [] }
        guard let verifiedOpenURLs else { return nil }
        return missingTabs(saved, openURLs: verifiedOpenURLs)
    }

    public enum TerminalOpenDecision: Equatable {
        case reuse, open, deferOpen
    }

    /// An incomplete probe can prove presence, but not absence.
    public static func terminalOpenDecision(
        directory: String, observedOpenDirectories: Set<String>, complete: Bool
    ) -> TerminalOpenDecision {
        if observedOpenDirectories.contains(directoryKey(directory)) { return .reuse }
        return complete ? .open : .deferOpen
    }

    /// Saved Git roots are canonical. Do not follow a root later replaced by a symlink.
    /// A missing or out-of-project working directory may fall back only to the existing root.
    public static func terminalTarget(savedDirectory: String, projectRoot: String) -> TerminalRestoreTarget? {
        guard isExistingDirectory(projectRoot) else { return nil }
        let root = directoryKey(projectRoot)
        guard root == projectRoot else { return nil }
        let prefix = root.hasSuffix("/") ? root : root + "/"
        if isExistingDirectory(savedDirectory) {
            let directory = directoryKey(savedDirectory)
            if directory == root || directory.hasPrefix(prefix) {
                return TerminalRestoreTarget(directory: directory, usedProjectRootFallback: false)
            }
        }
        return TerminalRestoreTarget(directory: root, usedProjectRootFallback: true)
    }

    /// An incomplete observation cannot establish title uniqueness for placement.
    public static func terminalPlacementTitle(
        directory: String, preferredTitle: String, capture: TerminalCaptureOutcome
    ) -> String? {
        guard capture.isComplete else { return nil }
        return terminalPlacementTitle(directory: directory, preferredTitle: preferredTitle, sessions: capture.sessions)
    }

    /// Only the selected session proves the context of a terminal window.
    /// Require a unique title among selected sessions before AX matches it again.
    public static func terminalPlacementTitle(
        directory: String, preferredTitle: String, sessions: [TerminalSessionEvidence]
    ) -> String? {
        let selected = sessions.filter(\.isSelected)
        let target = directoryKey(directory)
        let titleCounts = Dictionary(grouping: selected, by: \.windowTitle)
        let candidates = selected.filter {
            !$0.windowTitle.isEmpty && titleCounts[$0.windowTitle]?.count == 1
                && directoryKey($0.directory) == target
        }
        if candidates.contains(where: { $0.windowTitle == preferredTitle }) { return preferredTitle }
        return candidates.count == 1 ? candidates.first?.windowTitle : nil
    }

    private static func isExistingDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return path.hasPrefix("/") && !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            && FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    public static func directoryKey(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }
}
