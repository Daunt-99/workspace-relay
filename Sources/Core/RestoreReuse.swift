import Foundation

public enum RestoreReuse {
    /// Only skip URLs already open before this restore. Keep the saved ordering
    /// and let the caller decide how to group the remaining tabs.
    public static func missingTabs(_ saved: [SavedTab], openURLs: Set<URL>) -> [SavedTab] {
        saved.filter { !openURLs.contains($0.url) }
    }

    public static func directoryKey(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }
}
