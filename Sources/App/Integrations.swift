import AppKit
import ApplicationServices
import Foundation
import WorkspaceCore

struct CapturedWindow {
    let bundleID: String
    let appName: String
    let title: String
    let frame: CGRect?
    let documentPath: String?
    let isFocused: Bool
    var workspacePath: String? = nil
}

struct CapturedTab {
    let title: String
    let url: URL
    var frame: CGRect? = nil
    var windowID: Int? = nil
}

/// macOS-only adapters. Chrome is deliberately never enumerated by AX: it would expose
/// incognito window titles before Chromium can positively identify the window mode.
@MainActor
enum Integrations {
    static let chrome = "com.google.Chrome"
    static let terminal = "com.apple.Terminal"
    static let iTerm = "com.googlecode.iterm2"
    static let editors: Set<String> = ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"]
    static let supportedBundleIDs = editors.union([chrome, terminal, iTerm])

    static var accessibilityTrusted: Bool { AXIsProcessTrusted() }

    @discardableResult
    static func requestAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Useful from an explicit onboarding action. Queries no titles, paths, tabs, or contents.
    @discardableResult
    static func requestAutomation(bundleID: String) -> Bool {
        guard [chrome, terminal, iTerm].contains(bundleID),
              NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil else { return false }
        return appleScript("""
        with timeout of 5 seconds
            tell application id "\(bundleID)" to get count of windows
        end timeout
        """) != nil
    }

    static func windows(excluding: Set<String> = []) -> [CapturedWindow] {
        windowCapture(excluding: excluding).windows
    }

    static func windowCapture(excluding: Set<String>) -> (windows: [CapturedWindow], incompleteEditors: Set<String>) {
        guard accessibilityTrusted else { return ([], editors) }
        let excluded = Set(excluding.map { $0.lowercased() })
        var incompleteEditors: Set<String> = []
        var windows: [CapturedWindow] = []
        for app in NSWorkspace.shared.runningApplications {
            guard let id = app.bundleIdentifier, supportedBundleIDs.contains(id), id != chrome,
                  !excluded.contains(id.lowercased()) else { continue }
            let isEditor = editors.contains(id)
            let application = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(application, 0.35)
            let focused: AXUIElement? = attribute(application, kAXFocusedWindowAttribute)
            // Only a successful, typed empty list means there were no windows.
            guard let allWindows: [AXUIElement] = attribute(application, kAXWindowsAttribute) else {
                if isEditor { incompleteEditors.insert(id) }
                continue
            }
            let workspacePaths = isEditor ? editorWorkspacePaths(bundleID: id) : [:]
            for window in allWindows {
                guard let role: String = attribute(window, kAXRoleAttribute) else {
                    if isEditor { incompleteEditors.insert(id) }
                    continue
                }
                guard role == kAXWindowRole else { continue }
                let title = stringAttribute(window, kAXTitleAttribute)
                let document = stringAttribute(window, kAXDocumentAttribute)
                if isEditor && (title.incomplete || document.incomplete) {
                    incompleteEditors.insert(id)
                }
                windows.append(CapturedWindow(
                    bundleID: id, appName: app.localizedName ?? id, title: title.value ?? "",
                    frame: frame(of: window), documentPath: document.value.flatMap(localPath),
                    isFocused: focused.map { CFEqual($0, window) } ?? false,
                    workspacePath: uniqueWorkspace(title: title.value ?? "", candidates: workspacePaths)
                ))
            }
        }
        return (windows, incompleteEditors)
    }

    private static func stringAttribute(_ element: AXUIElement, _ key: String) -> (value: String?, incomplete: Bool) {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, key as CFString, &value) {
        case .success:
            let string = value as? String
            return (string, string == nil)
        case .noValue, .attributeUnsupported, .notImplemented:
            // Not all Electron windows publish these fields; missing isn't a timeout.
            return (nil, false)
        default:
            return (nil, true)
        }
    }

    static func chromeTabs(blockedDomains: Set<String>, includePresentation: Bool = true) -> [CapturedTab] {
        chromeCapture(blockedDomains: blockedDomains, includePresentation: includePresentation).tabs
    }

    static func chromeCapture(blockedDomains: Set<String>, includePresentation: Bool = true) -> (tabs: [CapturedTab], isComplete: Bool) {
        let filter = ChromeCapturePrivacy.filterScript(blockedDomains: blockedDomains)
        let bounds = includePresentation ? "bounds of browserWindow" : "{}"
        let windowIdentifier = includePresentation ? "id of browserWindow" : "0"
        let title = includePresentation ? "(title of browserTab)" : "\"" + "\""
        guard isRunning(chrome), let list = appleScript(filter + "\n" + """
        with timeout of 5 seconds
            tell application id "com.google.Chrome"
                set captures to {}
                set captureStatus to "complete"
                repeat with browserWindow in windows
                    try
                        -- Check mode before reading any title, URL, ID, or bounds.
                        if (mode of browserWindow as text) is "normal" then
                            set windowID to \(windowIdentifier)
                            set windowBounds to \(bounds)
                            repeat with browserTab in tabs of browserWindow
                                try
                                    set currentAddress to (URL of browserTab) as text
                                    -- The URL is needed to decide; do not read title for rejected tabs.
                                    if my allowedTabURL(currentAddress) then
                                        set end of captures to {currentAddress, \(title), windowBounds, windowID}
                                    end if
                                on error
                                    set captureStatus to "incomplete"
                                end try
                            end repeat
                        end if
                    on error
                        set captureStatus to "incomplete"
                    end try
                end repeat
                return {captureStatus, captures}
            end tell
        end timeout
        """), list.numberOfItems == 2,
              let status = list.atIndex(1)?.stringValue,
              let rows = list.atIndex(2), rows.descriptorType == 0x6c697374 else { return ([], false) }
        let tabs = descriptorItems(rows).compactMap { row -> CapturedTab? in
            guard let raw = row.atIndex(1)?.stringValue,
                  let url = URL(string: raw), isSafeWebURL(url) else { return nil }
            return CapturedTab(
                title: row.atIndex(2)?.stringValue ?? "", url: url,
                frame: row.atIndex(3).flatMap(chromeFrame),
                windowID: row.atIndex(4).map { Int($0.int32Value) }
            )
        }
        return (tabs, status == "complete" && tabs.count == rows.numberOfItems)
    }

    static func terminalDirectories(bundleID: String) -> [String] {
        var seen = Set<String>()
        return terminalSessions(bundleID: bundleID).compactMap {
            seen.insert($0.directory).inserted ? $0.directory : nil
        }
    }

    static func terminalSessions(bundleID: String) -> [TerminalSessionEvidence] {
        terminalCapture(bundleID: bundleID).sessions
    }

    static func terminalCapture(bundleID: String) -> TerminalCaptureOutcome {
        guard isRunning(bundleID) else { return .unavailable }
        let script: String
        switch bundleID {
        case terminal:
            script = """
            with timeout of 5 seconds
                tell application id "com.apple.Terminal"
                    set captures to {}
                    set anyReadFailure to false
                    set listedWindows to every window
                    set expectedWindows to count of listedWindows
                    repeat with terminalWindow in listedWindows
                        set rowsBeforeWindow to count of captures
                        try
                            set terminalWindowTitle to name of terminalWindow
                            set selectedTTY to tty of selected tab of terminalWindow
                            repeat with terminalTab in tabs of terminalWindow
                                try
                                    set sessionTTY to tty of terminalTab
                                    set end of captures to {"", sessionTTY, terminalWindowTitle, (sessionTTY is selectedTTY)}
                                on error
                                    set anyReadFailure to true
                                end try
                            end repeat
                        on error
                            set anyReadFailure to true
                        end try
                        if (count of captures) is rowsBeforeWindow then set anyReadFailure to true
                    end repeat
                    return {expectedWindows, anyReadFailure, captures}
                end tell
            end timeout
            """
        case iTerm:
            script = """
            with timeout of 5 seconds
                tell application id "com.googlecode.iterm2"
                    set captures to {}
                    set anyReadFailure to false
                    set listedWindows to every window
                    set expectedWindows to count of listedWindows
                    repeat with terminalWindow in listedWindows
                        set rowsBeforeWindow to count of captures
                        try
                            set terminalWindowTitle to name of terminalWindow
                            set selectedTTY to tty of current session of terminalWindow
                        on error
                            set anyReadFailure to true
                            set terminalWindowTitle to ""
                            set selectedTTY to ""
                        end try
                        repeat with terminalTab in tabs of terminalWindow
                            repeat with terminalSession in sessions of terminalTab
                                try
                                    set sessionPath to ""
                                    tell terminalSession
                                        try
                                            set candidate to variable named "session.path"
                                            if candidate is not missing value then set sessionPath to candidate as text
                                        end try
                                    end tell
                                    set sessionTTY to tty of terminalSession
                                    set end of captures to {sessionPath, sessionTTY, terminalWindowTitle, (sessionTTY is selectedTTY)}
                                on error
                                    set anyReadFailure to true
                                end try
                            end repeat
                        end repeat
                        if (count of captures) is rowsBeforeWindow then set anyReadFailure to true
                    end repeat
                    return {expectedWindows, anyReadFailure, captures}
                end tell
            end timeout
            """
        default: return .unavailable
        }
        guard let payload = appleScript(script), payload.numberOfItems == 3,
              let count = payload.atIndex(1), let hadReadFailure = payload.atIndex(2),
              let rawList = payload.atIndex(3) else { return .unavailable }
        let rows = descriptorItems(rawList)
        let sessions: [TerminalSessionEvidence] = rows.compactMap { row in
            let reportedPath = row.atIndex(1)?.stringValue
            let tty = row.atIndex(2)?.stringValue
            guard let path = reportedPath.flatMap(localPath) ?? tty.flatMap(ttyWorkingDirectory) else { return nil }
            return TerminalSessionEvidence(
                directory: path, windowTitle: row.atIndex(3)?.stringValue ?? "",
                isSelected: row.atIndex(4)?.booleanValue ?? false
            )
        }
        return TerminalCaptureOutcome(sessions: sessions, reportedWindows: Int(count.int32Value),
                                      rawSessionCount: rows.count, hadReadFailure: hadReadFailure.booleanValue)
    }

    @discardableResult
    static func setFrame(bundleID: String, matchingTitle: String?, matchingDocument: String?,
                         matchingWorkspace: String?, frame: CGRect) -> Bool {
        guard accessibilityTrusted, supportedBundleIDs.contains(bundleID), bundleID != chrome,
              !frame.isNull, frame.width > 0, frame.height > 0,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return false }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.35)
        guard let allWindows: [AXUIElement] = attribute(application, kAXWindowsAttribute) else { return false }
        var complete = true
        let windows = allWindows.filter { window in
            guard let role: String = attribute(window, kAXRoleAttribute) else {
                complete = false
                return false
            }
            return role == kAXWindowRole
        }
        let workspaces = matchingWorkspace == nil ? [:] : editorWorkspacePaths(bundleID: bundleID)
        let identities = windows.map { window in
            let title = stringAttribute(window, kAXTitleAttribute)
            let document: (value: String?, incomplete: Bool) = matchingDocument == nil
                ? (nil, false) : stringAttribute(window, kAXDocumentAttribute)
            if title.incomplete || document.incomplete { complete = false }
            return RestoreWindowIdentity(title: title.value ?? "", documentPath: document.value.flatMap(localPath),
                                         workspacePath: uniqueWorkspace(title: title.value ?? "", candidates: workspaces))
        }
        let index = RestoreWindowMatch.selectForPlacement(
            from: identities, title: matchingTitle, documentPath: matchingDocument,
            workspacePath: matchingWorkspace, editor: editors.contains(bundleID), complete: complete
        )
        guard let index else { return false }
        let target = windows[index]
        var origin = frame.origin
        var size = frame.size
        guard let point = AXValueCreate(.cgPoint, &origin),
              let dimensions = AXValueCreate(.cgSize, &size) else { return false }
        let sized = AXUIElementSetAttributeValue(target, kAXSizeAttribute as CFString, dimensions)
        let moved = AXUIElementSetAttributeValue(target, kAXPositionAttribute as CFString, point)
        return moved == .success && sized == .success
    }

    @discardableResult
    static func reopenChrome(_ urls: [URL], frame: CGRect? = nil) -> Bool {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: chrome) != nil else { return false }
        var seen = Set<String>()
        let urls = urls.filter { isSafeWebURL($0) && seen.insert($0.absoluteString).inserted }
        guard let first = urls.first else { return false }
        let additions = urls.dropFirst().map {
            "make new tab at end of tabs of restoredWindow with properties {URL:\(appleLiteral($0.absoluteString))}"
        }.joined(separator: "\n")
        let setBounds: String
        if let frame, [frame.minX, frame.minY, frame.maxX, frame.maxY].allSatisfy({ $0.isFinite && abs($0) < 100_000 }),
           frame.width > 0, frame.height > 0 {
            setBounds = """
            try
                set bounds of restoredWindow to {\(Int(frame.minX)), \(Int(frame.minY)), \(Int(frame.maxX)), \(Int(frame.maxY))}
            end try
            """
        } else { setBounds = "" }
        return appleScript("""
        with timeout of 10 seconds
            tell application id "com.google.Chrome"
                set restoredWindow to make new window with properties {mode:"normal"}
                if (mode of restoredWindow as text) is not "normal" then error "Could not create a normal Chrome window"
                set URL of active tab of restoredWindow to \(appleLiteral(first.absoluteString))
                \(additions)
                \(setBounds)
                activate
                return true
            end tell
        end timeout
        """)?.booleanValue == true
    }

    @discardableResult
    static func openTerminal(bundleID: String, directory: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard localPath(directory) != nil, !directory.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue,
              NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil else { return false }
        // Absolute path plus POSIX single-quote escaping: no interpolation or shell metacharacter evaluation.
        let command = appleLiteral("cd -- '" + directory.replacingOccurrences(of: "'", with: "'\\''") + "'")
        let body: String
        switch bundleID {
        case terminal:
            body = "do script \(command)"
        case iTerm:
            body = """
            set restoredWindow to create window with default profile
            tell current session of restoredWindow to write text \(command)
            """
        default: return false
        }
        return appleScript("""
        with timeout of 10 seconds
            tell application id "\(bundleID)"
                \(body)
                activate
                return true
            end tell
        end timeout
        """)?.booleanValue == true
    }

    @discardableResult
    static func openEditor(bundleID: String, path: String) -> Bool {
        guard editors.contains(bundleID), localPath(path) != nil,
              FileManager.default.fileExists(atPath: path),
              NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil else { return false }
        return run("/usr/bin/open", arguments: ["-b", bundleID, path]) != nil
    }

    static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private static func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        guard let point: AXValue = attribute(element, kAXPositionAttribute),
              let size: AXValue = attribute(element, kAXSizeAttribute),
              AXValueGetType(point) == .cgPoint, AXValueGetType(size) == .cgSize else { return nil }
        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(point, .cgPoint, &origin),
              AXValueGetValue(size, .cgSize, &dimensions),
              dimensions.width > 0, dimensions.height > 0 else { return nil }
        return CGRect(origin: origin, size: dimensions)
    }

    private static func chromeFrame(_ descriptor: NSAppleEventDescriptor) -> CGRect? {
        let values = descriptorItems(descriptor).map { CGFloat($0.int32Value) }
        guard values.count == 4, values[2] > values[0], values[3] > values[1] else { return nil }
        return CGRect(x: values[0], y: values[1], width: values[2] - values[0], height: values[3] - values[1])
    }

    private static func isSafeWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return false }
        return !url.absoluteString.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }

    private static func localPath(_ raw: String) -> String? {
        if raw.hasPrefix("/") { return raw }
        guard let url = URL(string: raw), url.isFileURL,
              url.host == nil || url.host == "" || url.host == "localhost",
              url.path.hasPrefix("/") else { return nil }
        return url.path
    }

    /// Electron can omit AXDocument. Match only unambiguous, exact workspace title tokens,
    /// not arbitrary path fragments. Read only the app's tiny workspace descriptor files.
    private static func editorWorkspacePaths(bundleID: String) -> [String: Set<String>] {
        let editorDirectory = bundleID == "com.microsoft.VSCode" ? "Code" : "Cursor"
        let storage = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(editorDirectory)/User/workspaceStorage", isDirectory: true)
        let descriptorKeys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let directories = try? FileManager.default.contentsOfDirectory(
            at: storage, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: .skipsHiddenFiles
        ) else { return [:] }
        var candidates: [String: Set<String>] = [:]
        for directory in directories.prefix(512) {
            guard let directoryInfo = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  directoryInfo.isDirectory == true, directoryInfo.isSymbolicLink == false else { continue }
            let descriptor = directory.appendingPathComponent("workspace.json")
            guard let info = try? descriptor.resourceValues(forKeys: descriptorKeys),
                  info.isRegularFile == true, info.isSymbolicLink == false, (info.fileSize ?? Int.max) <= 32_768,
                  let data = try? Data(contentsOf: descriptor),
                  let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let raw = (dict["folder"] ?? dict["workspace"]) as? String,
                  let path = localPath(raw), FileManager.default.fileExists(atPath: path) else { continue }
            let url = URL(fileURLWithPath: path)
            let name = url.pathExtension == "code-workspace" ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
            guard !name.isEmpty else { continue }
            candidates[name.lowercased(), default: []].insert(path)
        }
        return candidates
    }

    private static func uniqueWorkspace(title: String, candidates: [String: Set<String>]) -> String? {
        let separators = [" — ", " – ", " - ", " • "]
        let segments = separators.reduce([title]) { parts, delimiter in
            parts.flatMap { $0.components(separatedBy: delimiter) }
        }
        let matches = Set(segments.flatMap { segment -> [String] in
            let token = segment.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return Array(candidates[token] ?? [])
        })
        return matches.count == 1 ? matches.first : nil
    }

    private static func ttyWorkingDirectory(_ tty: String) -> String? {
        guard tty.range(of: #"^/dev/tty[a-zA-Z0-9]+$"#, options: .regularExpression) != nil,
              let processes = run("/bin/ps", arguments: ["-t", String(tty.dropFirst("/dev/".count)), "-o", "pid=,comm="]) else { return nil }
        let shells: Set<String> = ["zsh", "bash", "fish", "sh", "ksh", "tcsh", "csh", "nu", "xonsh", "dash"]
        let pids = processes.split(separator: "\n").compactMap { row -> Int? in
            let fields = row.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard fields.count == 2, let pid = Int(fields[0]), pid > 0 else { return nil }
            let executable = fields[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !executable.isEmpty else { return nil }
            let name = URL(fileURLWithPath: executable).lastPathComponent
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            return shells.contains(name) ? pid : nil
        }
        guard let pid = pids.max(),
              let output = run("/usr/sbin/lsof", arguments: ["-nP", "-a", "-p", String(pid), "-d", "cwd", "-F0n"]) else { return nil }
        for field in output.split(separator: "\0") {
            let entry = field.drop(while: { $0 == "\n" || $0 == "\r" })
            if entry.hasPrefix("n/") { return String(entry.dropFirst()) }
        }
        return nil
    }

    private static func run(_ executable: String, arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func appleScript(_ source: String) -> NSAppleEventDescriptor? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    private static func descriptorItems(_ descriptor: NSAppleEventDescriptor) -> [NSAppleEventDescriptor] {
        let count = descriptor.numberOfItems
        guard count > 0 else { return [] }
        return (1...count).compactMap { descriptor.atIndex($0) }
    }

    private static func appleLiteral(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
