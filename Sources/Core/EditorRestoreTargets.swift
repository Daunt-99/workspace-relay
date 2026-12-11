import Foundation

/// Keeps editor workspace identity separate from the document to reopen.
public struct EditorRestoreTargets: Equatable {
    public let workspace: String
    public let document: String?

    public init(window: SavedWindow, repoRoot: String, isAvailableWorkspace: (String) -> Bool) {
        let explicit = window.workspacePath.flatMap { isAvailableWorkspace($0) ? $0 : nil }
        let legacy = isAvailableWorkspace(window.path) ? window.path : nil
        workspace = explicit ?? legacy ?? repoRoot

        let pathWasWorkspace = window.path == window.workspacePath || legacy != nil
            || URL(fileURLWithPath: window.path).pathExtension.lowercased() == "code-workspace"
        document = !pathWasWorkspace && window.path != repoRoot ? window.path : nil
    }
}
