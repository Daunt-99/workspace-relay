import AppKit
import WorkspaceCore

@MainActor
enum WorkspaceRestore {
    static func apply(_ snapshot: ProjectSnapshot) async -> [String] {
        var failures: [String] = []
        var openedFolders = Set<String>()
        for window in snapshot.windows {
            let exists = FileManager.default.fileExists(atPath: window.path)
            switch window.bundleID {
            case "com.apple.Terminal", "com.googlecode.iterm2":
                let destination = exists ? window.path : snapshot.root
                if !Integrations.openTerminal(bundleID: window.bundleID, directory: destination) {
                    failures.append("Could not open " + window.bundleID)
                }
            case "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92":
                if openedFolders.insert(window.bundleID).inserted,
                   !Integrations.openEditor(bundleID: window.bundleID, path: snapshot.root) {
                    failures.append("Could not open " + window.bundleID)
                }
                if exists, window.path != snapshot.root,
                   !Integrations.openEditor(bundleID: window.bundleID, path: window.path) {
                    failures.append("Could not reopen " + URL(fileURLWithPath: window.path).lastPathComponent)
                }
            default: continue
            }
            if let frame = DisplayGeometry.restore(window.frame) {
                var placed = false
                for attempt in 0..<6 {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    if Integrations.setFrame(bundleID: window.bundleID,
                                             matchingTitle: attempt < 4 ? window.title : nil, frame: frame) {
                        placed = true
                        break
                    }
                }
                if !placed { failures.append("A window could not be positioned in " + window.bundleID) }
            }
        }
        // Preserve normal Chrome window groupings using their captured bounds.
        var browserGroups: [[SavedTab]] = []
        for tab in snapshot.tabs {
            if let index = browserGroups.firstIndex(where: { group in
                guard let first = group.first else { return false }
                return tab.windowID.map { first.windowID == $0 } ?? (first.windowID == nil && first.frame == tab.frame)
            }) {
                browserGroups[index].append(tab)
            } else { browserGroups.append([tab]) }
        }
        for group in browserGroups {
            if !Integrations.reopenChrome(group.map(\.url), frame: DisplayGeometry.restore(group.first?.frame)) {
                failures.append("Could not reopen Chrome tabs")
            }
        }
        return failures
    }
}
