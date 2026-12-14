import AppKit
import Combine
import WorkspaceCore

@MainActor
final class Coordinator: ObservableObject {
    @Published private(set) var projects: [ProjectSnapshot] = []
    @Published private(set) var message = ""
    @Published private(set) var restoring = false
    let preferences = Preferences()
    private var snapshots: [String: ProjectSnapshot] = [:]
    private var pending: [String: (snapshot: ProjectSnapshot, debounce: SnapshotDebounce)] = [:]
    private var store: SnapshotStore?
    private var activeRoot: String?
    private var tabFocus = TabFocusTracker()
    private var cachedRoots: [String: (root: String?, date: Date)] = [:]
    private var remotes: [String: URL] = [:]
    private var checkedRemotes: Set<String> = []
    private var promptsAfter = Date()
    private var currentSuggestion: NSAlert?
    private var restoreGate = RestoreRunGate()
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var subscriptions: Set<AnyCancellable> = []
    private var captureNotBefore = Date.distantPast

    var storageAvailable: Bool { store != nil }

    init() {
        do {
            let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
            let loaded = try SnapshotStore.openForCapture(
                path: dir.appendingPathComponent("Workspace Relay/snapshots.sqlite").path,
                blocklist: preferences.blocklist
            )
            snapshots = Dictionary(uniqueKeysWithValues: loaded.snapshots.map { ($0.root, $0) })
            store = loaded.store
            refresh()
        } catch {
            message = "Local snapshot storage is unavailable. Capture is off until a successful restart."
        }

        preferences.$paused.dropFirst().sink { [weak self] _ in
            Task { @MainActor in
                self?.activeRoot = nil
                self?.pending.removeAll()
                self?.tabFocus = TabFocusTracker()
            }
        }.store(in: &subscriptions)
    }

    func start() {
        guard storageAvailable, timer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.capture() } }
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.capture() }
        }
    }

    func applyBlocklist(apps: String, domains: String) {
        guard apps != preferences.apps || domains != preferences.domains else { return }
        let stoppingRestore = restoring
        restoreGate.invalidate()
        preferences.apps = apps
        preferences.domains = domains
        let policy = preferences.blocklist
        pending.removeAll()
        tabFocus = TabFocusTracker()
        for (root, old) in Array(snapshots) {
            let clean = policy.filtered(old)
            snapshots[root] = clean.windows.isEmpty && clean.tabs.isEmpty ? nil : clean
        }
        guard let store else {
            message = "Exclusions saved. Stored entries could not be purged until local storage is available."
            refresh()
            return
        }
        do {
            try store.purge(policy)
            message = stoppingRestore ? "Exclusions applied. Remaining restore work stopped." : "Exclusions applied."
        } catch {
            message = "Exclusions are active, but saved entries could not be purged."
        }
        refresh()
    }

    private func refresh() {
        projects = snapshots.values.sorted { ($0.lastActive, $0.root) > ($1.lastActive, $1.root) }
    }

    private func root(_ path: String, now: Date) -> String? {
        if let cached = cachedRoots[path], now.timeIntervalSince(cached.date) < 60 { return cached.root }
        if cachedRoots.count > 500 { cachedRoots.removeAll() }
        let found = GitProject.root(for: path)
        cachedRoots[path] = (found, now)
        return found
    }

    func capture() {
        let now = Date()
        guard let store, preferences.onboarded, !preferences.paused, !restoring, now >= captureNotBefore,
              Integrations.accessibilityTrusted else { return }
        let blocklist = preferences.blocklist
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let applications = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let windowCapture = Integrations.windowCapture(excluding: blocklist.apps)
        let windows = windowCapture.windows
        var groups: [String: [SavedWindow]] = [:]
        var focusedRoot: String?
        var terminals: [String: TerminalCaptureOutcome] = [:]
        for id in ["com.apple.Terminal", "com.googlecode.iterm2"]
        where applications.contains(id) && blocklist.allows(app: id) {
            terminals[id] = Integrations.terminalCapture(bundleID: id)
        }
        func add(_ w: CapturedWindow, path: String) {
            guard let project = root(path, now: now) else { return }
            let workspace = w.workspacePath.flatMap { candidate in
                root(candidate, now: now) == project ? candidate : nil
            }
            let entry = SavedWindow(bundleID: w.bundleID, title: w.title, path: path,
                                    frame: DisplayGeometry.capture(w.frame), workspacePath: workspace)
            if groups[project]?.contains(entry) != true { groups[project, default: []].append(entry) }
            if w.bundleID == front && w.isFocused && focusedRoot == nil { focusedRoot = project }
        }
        for window in windows where blocklist.allows(app: window.bundleID) {
            if terminals[window.bundleID] != nil { continue }
            if let path = window.documentPath, root(path, now: now) != nil {
                add(window, path: path)
            } else if let workspace = window.workspacePath {
                add(window, path: workspace)
            }
        }
        for (id, terminal) in terminals {
            let sessions = terminal.sessions
            let appWindows = windows.filter { $0.bundleID == id }
            let focus = appWindows.first(where: \.isFocused)
            let selected = sessions.first(where: { $0.isSelected && $0.windowTitle == focus?.title })
                ?? (appWindows.count == 1 ? sessions.first(where: \.isSelected) : nil)
            for session in sessions {
                let matches = appWindows.filter { $0.title == session.windowTitle }
                let captured = matches.count == 1 ? matches.first : (appWindows.count == 1 ? appWindows.first : nil)
                guard let project = root(session.directory, now: now) else { continue }
                let entry = SavedWindow(bundleID: id, title: captured?.title ?? "", path: session.directory,
                                        frame: DisplayGeometry.capture(captured?.frame))
                if groups[project]?.contains(entry) != true { groups[project, default: []].append(entry) }
            }
            if front == id, focus != nil, let selected {
                focusedRoot = root(selected.directory, now: now)
            }
        }

        if let next = focusedRoot, next != activeRoot {
            let prior = activeRoot
            activeRoot = next
            if let saved = snapshots[next] {
                do { try store.recordActivity(root: next, at: now) }
                catch { message = "Could not update the project’s last-active time." }
                if prior != nil { suggest(saved, now: now) }
            }
        }
        let chromeCapture = applications.contains(CaptureBlocklist.chrome) && blocklist.allows(app: CaptureBlocklist.chrome)
            ? Integrations.chromeCapture(blockedDomains: blocklist.domains) : (tabs: [], isComplete: false)
        let tabs = (chromeCapture.isComplete ? chromeCapture.tabs : [])
            .filter { blocklist.allows(url: $0.url) }
            .map { SavedTab(title: $0.title, url: $0.url, frame: DisplayGeometry.capture($0.frame), windowID: $0.windowID) }
        let observedRoot: String?
        if let current = activeRoot, let front, front == CaptureBlocklist.chrome || focusedRoot == current {
            observedRoot = current
        } else {
            observedRoot = nil
        }
        tabFocus.observe(urls: Set(tabs.map(\.url)), focusedProject: observedRoot, at: now)
        let roots = Set(groups.keys).union(snapshots.keys)
        for project in roots where !checkedRemotes.contains(project) {
            checkedRemotes.insert(project)
            remotes[project] = GitProject.remote(for: project)
        }
        let portsByRoot = Dictionary(uniqueKeysWithValues: roots.map { ($0, tabFocus.localPorts(for: $0)) })
        var attributed: [String: [SavedTab]] = [:]
        for tab in tabs {
            let candidates = roots.map {
                ProjectEvidence(root: $0, remote: remotes[$0], knownPorts: portsByRoot[$0] ?? [],
                                overlapSeconds: tabFocus.seconds(for: tab.url, project: $0))
            }
            if let winner = TabAttribution.winner(for: tab, candidates: candidates) {
                attributed[winner, default: []].append(tab)
            }
        }

        // A closed or hidden workspace is not an empty workspace. Only replace
        // slices we could observe while the project is present.
        let incompleteApps = windowCapture.incompleteEditors.union(
            terminals.compactMap { $0.value.isComplete ? nil : $0.key }
        )
        for (project, projectWindows) in groups {
            let old = pending[project]?.snapshot ?? snapshots[project]
            let reconciledWindows = WindowCaptureMerge.keepingUnobservedWindows(
                observed: projectWindows, previous: old?.windows ?? [], runningApps: applications,
                incompleteApps: incompleteApps, blocklist: blocklist
            )
            let visibleTabs = attributed[project] ?? []
            let snapshot = blocklist.filtered(ProjectSnapshot(
                root: project, lastActive: focusedRoot == project ? now : (old?.lastActive ?? now),
                windows: reconciledWindows,
                tabs: ChromeTabCaptureMerge.tabsForObservedProject(
                    previous: old?.tabs ?? [], attributed: visibleTabs,
                    complete: chromeCapture.isComplete, eligibleTabCount: tabs.count, blocklist: blocklist
                )
            ))
            if let existing = snapshots[project], existing.sameWorkspace(as: snapshot) {
                pending[project] = nil
                if focusedRoot == project { snapshots[project]?.lastActive = now }
            } else if pending[project]?.snapshot.sameWorkspace(as: snapshot) == true {
                pending[project]?.snapshot.lastActive = snapshot.lastActive
            } else {
                var debounce = pending[project]?.debounce ?? SnapshotDebounce(at: now)
                debounce.recordChange(at: now)
                pending[project] = (snapshot, debounce)
            }
        }
        flush(now: now)
        refresh()
    }

    func flush(now: Date = Date(), force: Bool = false) {
        guard let store else { return }
        for (key, value) in Array(pending)
        where force || value.debounce.ready(at: now, quietSeconds: preferences.snapshotSeconds) {
            do {
                try store.saveIfChanged(value.snapshot)
                snapshots[key] = value.snapshot
                pending[key] = nil
            } catch { message = "Could not save a snapshot: " + error.localizedDescription }
        }
    }

    func restore(_ project: ProjectSnapshot) {
        guard !restoring else { return }
        guard let saved = snapshots[project.root] else { message = "That project no longer has a saved workspace."; return }
        guard Integrations.accessibilityTrusted else { message = "Grant Accessibility permission before restoring."; return }
        let ticket = restoreGate.issue()
        restoring = true
        message = "Restoring " + saved.name + "…"
        Task { @MainActor in
            let failures = await WorkspaceRestore.apply(saved, blocklist: preferences.blocklist,
                                                        canContinue: { self.restoreGate.isCurrent(ticket) })
            captureNotBefore = Date().addingTimeInterval(5)
            restoring = false
            guard restoreGate.isCurrent(ticket) else { return }
            message = failures.isEmpty ? "Restored " + saved.name : failures.joined(separator: " · ")
        }
    }

    func restoreMostRecent() {
        if let selected = activeRoot.flatMap({ snapshots[$0] }) ?? projects.first { restore(selected) }
        else { message = "No saved project yet." }
    }

    func clear() {
        guard let store else {
            message = "Could not clear snapshots: local storage is unavailable."
            return
        }
        let stoppingRestore = restoring
        restoreGate.invalidate()
        do {
            try store.clear()
            pending.removeAll()
            snapshots.removeAll()
            tabFocus = TabFocusTracker()
            refresh()
            message = stoppingRestore ? "Local snapshots cleared. Remaining restore work stopped." : "Local snapshots cleared."
        } catch { message = "Could not clear local snapshots." }
    }

    private func suggest(_ project: ProjectSnapshot, now: Date) {
        guard preferences.suggestions, now > promptsAfter, currentSuggestion == nil else { return }
        promptsAfter = now.addingTimeInterval(180)
        let alert = NSAlert()
        alert.messageText = "Restore " + project.name + "?"
        alert.informativeText = "Looks like you switched projects. Restore its saved workspace, or keep working as is."
        alert.addButton(withTitle: "Restore")
        alert.addButton(withTitle: "Not now")
        currentSuggestion = alert
        let ticket = restoreGate.issue()
        let expectedRoot = project.root
        // Schedule outside the AX observation callback.
        Task { @MainActor in
            defer { currentSuggestion = nil }
            @MainActor func currentTarget() -> ProjectSnapshot? {
                restoreGate.suggestedSnapshot(ticket: ticket, expectedRoot: expectedRoot,
                    activeRoot: activeRoot, current: snapshots[expectedRoot],
                    suggestionsEnabled: preferences.suggestions && !preferences.paused && !restoring)
            }
            guard currentTarget() != nil else { return }
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn, let target = currentTarget() {
                restore(target)
            }
        }
    }
}
