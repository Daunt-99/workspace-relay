import Foundation

/// Keeps the verified workspace separate from the optional document to reopen.
public struct EditorRestoreTargets: Equatable {
    public let workspace: String
    public let document: String?
    public let unavailableWorkspace: String?
    public let unavailableDocument: String?
}

public enum EditorRestoreTargetResolver {
    private struct LocalTarget {
        let path: String
        let isDirectory: Bool
        let isRegularFile: Bool

        var isWorkspace: Bool {
            isDirectory || (isRegularFile && EditorRestoreTargetResolver.hasWorkspaceExtension(path))
        }
    }

    public static func resolve(window: SavedWindow, repoRoot: String) -> EditorRestoreTargets? {
        guard let root = localTarget(repoRoot), root.isDirectory, root.path == repoRoot,
              GitProject.root(for: root.path) == root.path else { return nil }

        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        func inProject(_ target: LocalTarget?) -> LocalTarget? {
            guard let target, target.path == root.path || target.path.hasPrefix(prefix),
                  GitProject.root(for: target.path) == root.path else { return nil }
            return target
        }

        let localSavedPath = localTarget(window.path)
        let pathWasWorkspace = window.path == window.workspacePath || window.path == repoRoot
            || hasWorkspaceExtension(window.path) || (window.workspacePath == nil && localSavedPath?.isWorkspace == true)
        let explicit = window.workspacePath.flatMap { inProject(localTarget($0)) }
        let legacy = window.workspacePath == nil && pathWasWorkspace ? inProject(localSavedPath) : nil
        let workspace = explicit.flatMap { $0.isWorkspace ? $0.path : nil }
            ?? legacy.flatMap { $0.isWorkspace ? $0.path : nil } ?? root.path

        let documentCandidate = pathWasWorkspace ? nil : inProject(localSavedPath)
        let document = documentCandidate.flatMap { $0.isRegularFile ? $0.path : nil }
        let suggestedWorkspace = window.workspacePath ?? (pathWasWorkspace ? window.path : nil)
        let validatedSuggested = window.workspacePath == nil ? legacy : explicit
        let unavailableWorkspace = validatedSuggested?.isWorkspace == true ? nil : suggestedWorkspace

        return EditorRestoreTargets(workspace: workspace, document: document,
                                    unavailableWorkspace: unavailableWorkspace,
                                    unavailableDocument: pathWasWorkspace || document != nil ? nil : window.path)
    }

    private static func hasWorkspaceExtension(_ path: String) -> Bool {
        URL(fileURLWithPath: path).pathExtension.lowercased() == "code-workspace"
    }

    private static func localTarget(_ path: String) -> LocalTarget? {
        guard path.hasPrefix("/"), !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        guard let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey]),
              info.isDirectory == true || info.isRegularFile == true else { return nil }
        return LocalTarget(path: url.path, isDirectory: info.isDirectory == true, isRegularFile: info.isRegularFile == true)
    }
}
