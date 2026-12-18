import AppKit
import WorkspaceCore

@MainActor
enum WorkspaceRestore {
    private struct WorkspaceKey: Hashable {
        let bundleID: String
        let path: String
    }

    static func apply(
        _ original: ProjectSnapshot, blocklist: CaptureBlocklist, canContinue: () -> Bool
    ) async -> [String] {
        guard canContinue() else { return [] }
        let plan = RestorePreflight(
            original, blocklist: blocklist,
            supportedWindowApps: Integrations.editors.union([Integrations.terminal, Integrations.iTerm])
        )
        guard let snapshot = plan.actionableSnapshot else {
            return [plan.hasUnsupportedWindows
                ? "Nothing to restore: no saved windows or tabs are supported and allowed"
                : "Nothing to restore: no saved windows or tabs are allowed"]
        }
        var failures = plan.hasUnsupportedWindows ? ["Skipped saved windows from unsupported apps"] : []
        var openedWorkspaces = Set<WorkspaceKey>()
        let terminalIDs = Set(snapshot.windows.map(\.bundleID)).intersection([Integrations.terminal, Integrations.iTerm])
        let terminalRootIsUsable = !terminalIDs.isEmpty && GitProject.root(for: snapshot.root) == snapshot.root
        var openDirectories: [String: Set<String>] = [:]
        var completeTerminalLists: Set<String> = []
        var deferredTerminalApps: Set<String> = []
        for id in terminalIDs where terminalRootIsUsable {
            if Integrations.isRunning(id) {
                let capture = Integrations.terminalCapture(bundleID: id)
                openDirectories[id] = Set(capture.sessions.map { RestoreReuse.directoryKey($0.directory) })
                if capture.isComplete { completeTerminalLists.insert(id) }
            } else {
                completeTerminalLists.insert(id)
            }
        }
        for window in snapshot.windows {
            guard canContinue() else { return failures }
            var expectedEditorDocument: String? = nil
            var expectedEditorWorkspace: String? = nil
            var expectedTerminalDirectory: String? = nil
            switch window.bundleID {
            case "com.apple.Terminal", "com.googlecode.iterm2":
                guard terminalRootIsUsable,
                      let target = RestoreReuse.terminalTarget(savedDirectory: window.path, projectRoot: snapshot.root) else {
                    failures.append("Terminal restore skipped: project folder is unavailable")
                    continue
                }
                let directory = target.directory
                switch RestoreReuse.terminalOpenDecision(
                    directory: directory, observedOpenDirectories: openDirectories[window.bundleID] ?? [],
                    complete: completeTerminalLists.contains(window.bundleID)
                ) {
                case .reuse: break
                case .deferOpen:
                    if deferredTerminalApps.insert(window.bundleID).inserted {
                        let app = window.bundleID == Integrations.terminal ? "Terminal" : "iTerm2"
                        failures.append("Some \(app) sessions were not reopened because open sessions could not be verified")
                    }
                    continue
                case .open:
                    guard Integrations.openTerminal(bundleID: window.bundleID, directory: directory) else {
                        failures.append("Could not open " + window.bundleID)
                        continue
                    }
                    openDirectories[window.bundleID, default: []].insert(directory)
                }
                if target.usedProjectRootFallback {
                    failures.append("Saved terminal folder unavailable; used the project folder")
                    continue
                }
                expectedTerminalDirectory = directory
            case "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92":
                guard let targets = EditorRestoreTargetResolver.resolve(window: window, repoRoot: snapshot.root) else {
                    failures.append("Editor restore skipped: project folder is unavailable")
                    continue
                }
                if let unavailable = targets.unavailableWorkspace {
                    failures.append("Editor workspace missing or outside the project: "
                                    + URL(fileURLWithPath: unavailable).lastPathComponent
                                    + "; using " + URL(fileURLWithPath: targets.workspace).lastPathComponent)
                }
                let key = WorkspaceKey(bundleID: window.bundleID, path: targets.workspace)
                if !openedWorkspaces.contains(key) {
                    guard Integrations.openEditor(bundleID: window.bundleID, path: targets.workspace) else {
                        failures.append("Could not open " + URL(fileURLWithPath: targets.workspace).lastPathComponent)
                        continue
                    }
                    openedWorkspaces.insert(key)
                }
                if let unavailable = targets.unavailableDocument {
                    failures.append("Editor file missing or outside the project: " + URL(fileURLWithPath: unavailable).lastPathComponent)
                    continue
                }
                if let document = targets.document {
                    guard Integrations.openEditor(bundleID: window.bundleID, path: document) else {
                        failures.append("Could not reopen " + URL(fileURLWithPath: document).lastPathComponent)
                        continue
                    }
                    expectedEditorDocument = document
                } else if targets.unavailableWorkspace != nil {
                    // The fallback window is not the window that was saved.
                    continue
                } else {
                    expectedEditorWorkspace = targets.workspace
                }
            default: continue
            }
            if let frame = DisplayGeometry.restore(window.frame) {
                var placed = false
                for _ in 0..<(expectedTerminalDirectory == nil ? 6 : 3) {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    guard canContinue() else { return failures }
                    let matchingTitle: String
                    if let directory = expectedTerminalDirectory {
                        guard let title = RestoreReuse.terminalPlacementTitle(
                            directory: directory, preferredTitle: window.title,
                            capture: Integrations.terminalCapture(bundleID: window.bundleID)
                        ) else { continue }
                        matchingTitle = title
                    } else {
                        matchingTitle = window.title
                    }
                    if Integrations.setFrame(bundleID: window.bundleID,
                                             matchingTitle: matchingTitle,
                                             matchingDocument: expectedEditorDocument,
                                             matchingWorkspace: expectedEditorWorkspace, frame: frame) {
                        placed = true
                        break
                    }
                }
                if !placed { failures.append("A window could not be positioned in " + window.bundleID) }
            }
        }
        // Preserve normal Chrome window groupings using their captured bounds.
        guard canContinue() else { return failures }
        guard !snapshot.tabs.isEmpty else { return failures }
        let openBrowserURLs: Set<URL>?
        if Integrations.isRunning(Integrations.chrome) {
            let capture = Integrations.chromeCapture(blockedDomains: blocklist.domains, includePresentation: false)
            openBrowserURLs = capture.isComplete ? Set(capture.tabs.map(\.url)) : nil
        } else {
            openBrowserURLs = []
        }
        guard let missingTabs = RestoreReuse.chromeTabsToOpen(snapshot.tabs, verifiedOpenURLs: openBrowserURLs) else {
            failures.append("Chrome tabs were not reopened because open tabs could not be verified")
            return failures
        }
        var browserGroups: [[SavedTab]] = []
        for tab in missingTabs {
            if let index = browserGroups.firstIndex(where: { group in
                guard let first = group.first else { return false }
                return tab.windowID.map { first.windowID == $0 } ?? (first.windowID == nil && first.frame == tab.frame)
            }) {
                browserGroups[index].append(tab)
            } else { browserGroups.append([tab]) }
        }
        for group in browserGroups {
            guard canContinue() else { return failures }
            if !Integrations.reopenChrome(group.map(\.url), frame: DisplayGeometry.restore(group.first?.frame)) {
                failures.append("Could not reopen Chrome tabs")
            }
        }
        return failures
    }
}
