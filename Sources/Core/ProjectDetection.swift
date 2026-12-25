import Foundation

public struct ProjectEvidence {
    public let root: String
    public let remote: URL?
    public let knownPorts: Set<Int>
    public let overlapSeconds: TimeInterval
    public init(root: String, remote: URL?, knownPorts: Set<Int>, overlapSeconds: TimeInterval) {
        self.root = root; self.remote = remote; self.knownPorts = knownPorts; self.overlapSeconds = overlapSeconds
    }
}

public enum TabAttribution {
    public static func score(_ tab: SavedTab, for e: ProjectEvidence) -> Int {
        var result = 0
        if let remote = e.remote, remote.host?.lowercased() == tab.url.host?.lowercased() {
            let prefix = remote.path.replacingOccurrences(of: #"\.git/?$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            let path = tab.url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            if !prefix.isEmpty && (path == prefix || path.hasPrefix(prefix + "/")) { result += 10 }
        }
        if let host = tab.url.host?.lowercased(), ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host),
           let port = tab.url.port, e.knownPorts.contains(port) { result += 6 }
        let name = URL(fileURLWithPath: e.root).lastPathComponent
        if name.count >= 3, tab.title.range(of: "(?<![A-Za-z0-9])" + NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z0-9])",
            options: [.caseInsensitive, .regularExpression]) != nil { result += 4 }
        if e.overlapSeconds >= 15 { result += 3 }
        else if e.overlapSeconds >= 5 { result += 1 }
        return result
    }

    public static func winner(for tab: SavedTab, candidates: [ProjectEvidence]) -> String? {
        let ranked = candidates.map { ($0.root, score(tab, for: $0)) }.sorted { $0.1 > $1.1 }
        guard let best = ranked.first, best.1 >= 6,
              ranked.count == 1 || best.1 - ranked[1].1 >= 2 else { return nil }
        return best.0
    }
}

public enum GitProject {
    private static func git(_ arguments: [String], in location: URL) -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        task.arguments = ["-C", location.path] + arguments
        var env = ProcessInfo.processInfo.environment
        for key in env.keys.filter({ $0.hasPrefix("GIT_") }) { env.removeValue(forKey: key) }
        env["GIT_TERMINAL_PROMPT"] = "0"
        // Avoid Git's Command Line Tools installer prompt on a fresh machine.
        #if os(macOS)
        guard FileManager.default.fileExists(atPath: "/Library/Developer/CommandLineTools/usr/bin/git")
            || FileManager.default.fileExists(atPath: "/Applications/Xcode.app/Contents/Developer/usr/bin/git")
            || env["DEVELOPER_DIR"] != nil else { return nil }
        #endif
        task.environment = env
        let output = Pipe()
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .newlines)
    }

    public static func root(for path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory) else { return nil }
        let folder = isDirectory.boolValue ? file : file.deletingLastPathComponent()
        guard let result = git(["rev-parse", "--show-toplevel"], in: folder), result.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: result).resolvingSymlinksInPath().path
    }

    public static func remote(for root: String) -> URL? {
        guard let raw = git(["config", "--get", "remote.origin.url"], in: URL(fileURLWithPath: root)) else { return nil }
        if let c = URLComponents(string: raw), let host = c.host, !c.path.isEmpty {
            var clean = URLComponents()
            clean.scheme = "https"; clean.host = host; clean.path = c.path
            return clean.url
        }
        let stripped = raw.split(separator: "@", maxSplits: 1).last.map(String.init) ?? raw
        let parts = stripped.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[0].contains("/") else { return nil }
        var url = URLComponents()
        url.scheme = "https"; url.host = parts[0]; url.path = "/" + parts[1]
        return url.url
    }
}
