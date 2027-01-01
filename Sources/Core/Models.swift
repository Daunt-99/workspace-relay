import CoreGraphics
import Foundation

public struct RelativeFrame: Codable, Equatable {
    public var displayID: UInt32
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(displayID: UInt32, x: Double, y: Double, width: Double, height: Double) {
        self.displayID = displayID; self.x = x; self.y = y
        self.width = width; self.height = height
    }

    public func restored(in visible: CGRect) -> CGRect {
        let w = min(visible.width, max(min(240, visible.width), visible.width * width))
        let h = min(visible.height, max(min(140, visible.height), visible.height * height))
        return CGRect(
            x: min(visible.maxX - w, max(visible.minX, visible.minX + x * visible.width)),
            y: min(visible.maxY - h, max(visible.minY, visible.minY + y * visible.height)),
            width: w, height: h
        )
    }
}

public struct SavedWindow: Codable, Equatable {
    public var bundleID: String
    public var title: String
    public var path: String
    public var frame: RelativeFrame?
    public var workspacePath: String?
    public init(bundleID: String, title: String, path: String, frame: RelativeFrame?, workspacePath: String? = nil) {
        self.bundleID = bundleID; self.title = title; self.path = path; self.frame = frame
        self.workspacePath = workspacePath
    }
}

public struct SavedTab: Codable, Equatable {
    public var title: String
    public var url: URL
    public var frame: RelativeFrame?
    public var windowID: Int?
    public init(title: String, url: URL, frame: RelativeFrame? = nil, windowID: Int? = nil) {
        self.title = title; self.url = url; self.frame = frame; self.windowID = windowID
    }
}

public struct ProjectSnapshot: Codable, Equatable, Identifiable {
    public var root: String
    public var lastActive: Date
    public var windows: [SavedWindow]
    public var tabs: [SavedTab]
    public var id: String { root }
    public var name: String { URL(fileURLWithPath: root).lastPathComponent }
    public init(root: String, lastActive: Date = Date(), windows: [SavedWindow] = [], tabs: [SavedTab] = []) {
        self.root = root; self.lastActive = lastActive; self.windows = windows; self.tabs = tabs
    }
    public func sameWorkspace(as other: Self) -> Bool {
        root == other.root && windows == other.windows && tabs == other.tabs
    }
}

public struct CaptureBlocklist {
    public static let chrome = "com.google.Chrome"
    public let apps: Set<String>
    public let domains: Set<String>

    // People often paste the name Finder shows instead of a bundle ID.
    // Match only exact aliases for supported apps; preserve custom IDs.
    private static let aliases = [
        "chrome": chrome, "google chrome": chrome,
        "terminal": "com.apple.Terminal",
        "iterm": "com.googlecode.iterm2", "iterm2": "com.googlecode.iterm2",
        "code": "com.microsoft.VSCode", "vs code": "com.microsoft.VSCode",
        "vscode": "com.microsoft.VSCode", "visual studio code": "com.microsoft.VSCode",
        "cursor": "com.todesktop.230313mzl4w4u92"
    ]

    public init(apps: [String] = [], domains: [String] = []) {
        var rules = Set<String>()
        for input in apps {
            let rule = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !rule.isEmpty else { continue }
            rules.insert(rule)
            let name = rule.hasSuffix(".app") ? String(rule.dropLast(4)) : rule
            if let id = Self.aliases[name] { rules.insert(id.lowercased()) }
        }
        self.apps = rules
        self.domains = Set(domains.compactMap(Self.domainRule))
    }

    // A pasted web URL or wildcard should not silently disable a privacy rule.
    // Domain exclusions cover the apex and all subdomains, regardless of port.
    private static func domainRule(_ input: String) -> String? {
        var rule = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Address bars often omit the scheme when copying a host with a
        // port or path. Parse the authority, not the path, as the exclusion.
        let address: String
        if rule.hasPrefix("https://") || rule.hasPrefix("http://") {
            address = rule
        } else if rule.hasPrefix("//") {
            address = "https:" + rule
        } else {
            address = "https://" + rule
        }
        if let host = URLComponents(string: address)?.host, !host.isEmpty {
            rule = host
        }
        if rule.hasPrefix("*.") { rule.removeFirst(2) }
        rule = rule.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return rule.isEmpty ? nil : rule
    }

    public func allows(app: String) -> Bool { !apps.contains(app.lowercased()) }

    public func allows(url: URL) -> Bool {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = c.scheme?.lowercased(), ["http", "https"].contains(scheme),
              c.user == nil, c.password == nil, let host = c.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              !host.isEmpty else { return false }
        return !domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    public func filtered(_ snapshot: ProjectSnapshot) -> ProjectSnapshot {
        var result = snapshot
        result.windows.removeAll { !allows(app: $0.bundleID) }
        result.tabs.removeAll { !allows(app: Self.chrome) || !allows(url: $0.url) }
        return result
    }
}
