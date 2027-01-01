import AppKit
import Carbon.HIToolbox
import SwiftUI
import Combine
import WorkspaceCore
import Sparkle

@main
@MainActor
struct WorkspaceRelayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // No WindowGroup: this accessory app should not create a window at launch.
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Coordinator()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private lazy var settingsFlags = SettingsFlags(apps: model.preferences.apps, domains: model.preferences.domains)
    private var hotkey: HotKey?
    private var updater: SPUStandardUpdaterController?
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
           let url = URL(string: feed), url.scheme == "https", url.host != nil,
           let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
           Data(base64Encoded: key)?.count == 32 {
            updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Workspace Relay")
            button.toolTip = "Workspace Relay"
            button.target = self
            button.action = #selector(togglePopover)
        }
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 365, height: 400)
        popover.contentViewController = NSHostingController(rootView: MenuContent(
            model: model, preferences: model.preferences,
            restore: { [weak self] project in self?.popover.performClose(nil); self?.model.restore(project) },
            settings: { [weak self] in self?.showSettings() },
            checkForUpdates: updater == nil ? nil : { [weak self] in self?.updater?.checkForUpdates(nil) }
        ))
        hotkey = HotKey { [weak model] in model?.restoreMostRecent() }
        model.preferences.$hotkey.removeDuplicates().sink { [weak self] key in
            self?.register(key)
        }.store(in: &subscriptions)
        model.start()
        if !model.preferences.onboarded { showSettings() }
    }

    func applicationWillTerminate(_ notification: Notification) { model.flush(force: true) }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
    }

    private func register(_ key: String) {
        let options: [String: UInt32] = ["R": UInt32(kVK_ANSI_R), "P": UInt32(kVK_ANSI_P), "W": UInt32(kVK_ANSI_W)]
        if hotkey?.update(key: options[key]) == false {
            NSLog("Workspace Relay: global shortcut registration was refused by macOS.")
        }
    }

    private func showSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsContent(model: model, preferences: model.preferences, flags: settingsFlags))
            let window = NSWindow(contentViewController: controller)
            window.title = "Workspace Relay"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 500, height: 620))
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

@MainActor
private struct MenuContent: View {
    @ObservedObject var model: Coordinator
    @ObservedObject var preferences: Preferences
    let restore: (ProjectSnapshot) -> Void
    let settings: () -> Void
    let checkForUpdates: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: "rectangle.on.rectangle")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Workspace Relay").font(.headline)
                    Text(!model.storageAvailable ? "Local storage unavailable" :
                            preferences.paused ? "Capture paused" : "Your projects, ready to resume")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: settings) {
                    Image(systemName: "gearshape").accessibilityLabel("Settings")
                }.buttonStyle(.borderless)
            }.padding(15)
            Divider()
            if model.projects.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No projects yet").font(.headline)
                    Text(model.storageAvailable
                         ? "Open a Git repo in VS Code, Cursor, Terminal, or iTerm2. A snapshot appears after the capture interval."
                         : "Capture is off. Quit and reopen Workspace Relay after checking access to local storage.")
                        .font(.callout).foregroundStyle(.secondary)
                }.padding(17).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(model.projects) { project in
                            HStack(spacing: 10) {
                                Image(systemName: "folder").foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(project.name).font(.headline).lineLimit(1).help(project.root)
                                    Text(project.lastActive, style: .relative)
                                        .font(.caption).foregroundStyle(.secondary)
                                        .accessibilityLabel(Text("Last active \(project.lastActive, style: .relative)"))
                                }
                                Spacer()
                                Button("Restore") { restore(project) }.disabled(model.restoring)
                            }
                        }
                    }.padding(15)
                }.frame(maxHeight: 290)
            }
            Divider()
            if !model.message.isEmpty {
                Text(model.message).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(3).padding(.horizontal, 12).padding(.top, 9)
            }
            HStack {
                Button(preferences.paused ? "Resume Capture" : "Pause Capture") { preferences.paused.toggle() }
                    .disabled(!model.storageAvailable)
                Spacer()
                if let checkForUpdates { Button("Check for Updates", action: checkForUpdates) }
                Button("Quit") { NSApp.terminate(nil) }
            }.buttonStyle(.borderless).padding(12)
        }.frame(width: 365)
    }
}

@MainActor
private final class SettingsFlags: ObservableObject {
    @Published var trusted = Integrations.accessibilityTrusted
    @Published var confirmClear = false
    @Published var automationResults: [String: String] = [:]
    @Published var draftApps: String
    @Published var draftDomains: String

    init(apps: String, domains: String) {
        draftApps = apps
        draftDomains = domains
    }
}

@MainActor
private struct SettingsContent: View {
    private struct AutomationTarget: Identifiable {
        let id: String
        let name: String
    }

    private let automationTargets = [
        AutomationTarget(id: CaptureBlocklist.chrome, name: "Chrome"),
        AutomationTarget(id: Integrations.terminal, name: "Terminal"),
        AutomationTarget(id: Integrations.iTerm, name: "iTerm2")
    ]
    @ObservedObject var model: Coordinator
    @ObservedObject var preferences: Preferences
    @ObservedObject var flags: SettingsFlags
    private let pulse = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(preferences.onboarded ? "Settings" : "Set up Workspace Relay")
                    .font(.largeTitle.weight(.semibold))
                Text("Snapshots stay on this Mac. Grant only the integrations you want to use.")
                    .foregroundStyle(.secondary)
                if !model.storageAvailable {
                    Label("Local snapshot storage is unavailable. Capture is off until a successful restart.",
                          systemImage: "exclamationmark.triangle")
                        .font(.callout)
                }
                GroupBox("Permissions") {
                    VStack(alignment: .leading, spacing: 9) {
                        Label(flags.trusted ? "Accessibility is enabled" : "Accessibility is required",
                              systemImage: flags.trusted ? "checkmark.circle.fill" : "exclamationmark.circle")
                        Text("Enable Workspace Relay in System Settings → Privacy & Security → Accessibility.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Request Accessibility Access") { flags.trusted = Integrations.requestAccessibility() }
                        Divider()
                        Text("Automation is optional for Chrome, Terminal, and iTerm2. Open the apps you want to connect and request access below.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Request Automation for Running Apps") {
                            let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
                            let blocklist = preferences.blocklist
                            var results: [String: String] = [:]
                            for target in automationTargets {
                                if !blocklist.allows(app: target.id) {
                                    results[target.id] = "Excluded"
                                } else if !running.contains(target.id) {
                                    results[target.id] = "Open the app first"
                                } else {
                                    results[target.id] = Integrations.requestAutomation(bundleID: target.id)
                                        ? "Access confirmed" : "Access not confirmed"
                                }
                            }
                            flags.automationResults = results
                        }
                        if !flags.automationResults.isEmpty {
                            Text("Last Automation check").font(.caption.bold())
                            ForEach(automationTargets) { target in
                                HStack {
                                    Text(target.name)
                                    Spacer()
                                    Text(flags.automationResults[target.id] ?? "Not checked")
                                        .foregroundStyle(.secondary)
                                }.font(.caption)
                            }
                            Text("Review the macOS prompts or check Privacy & Security → Automation.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }
                if !preferences.onboarded {
                    Button("Start Capturing") { preferences.onboarded = true; model.capture() }
                        .buttonStyle(.borderedProminent).disabled(!flags.trusted || !model.storageAvailable)
                }
                GroupBox("Capture and shortcuts") {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Snapshot delay", selection: $preferences.snapshotSeconds) {
                            ForEach([10.0, 20.0, 30.0, 60.0, 120.0], id: \.self) {
                                Text("\(Int($0)) seconds").tag($0)
                            }
                        }
                        Picker("Restore hotkey", selection: $preferences.hotkey) {
                            Text("Off").tag("Off")
                            ForEach(["R", "P", "W"], id: \.self) { Text("⌃⌥⌘" + $0).tag($0) }
                        }
                        Toggle("Suggest a restore when I switch projects", isOn: $preferences.suggestions)
                        Toggle("Pause capture", isOn: $preferences.paused).disabled(!model.storageAvailable)
                    }.padding(6)
                }
                GroupBox("Never capture") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Separate entries with a comma or newline. Domains also match their subdomains.")
                            .font(.caption).foregroundStyle(.secondary)
                        TextField("App names or bundle IDs (Chrome, com.apple.Terminal)", text: $flags.draftApps)
                        TextField("Domains (example.com)", text: $flags.draftDomains)
                        Text(model.storageAvailable
                             ? "Applying exclusions also removes matching items from saved snapshots."
                             : "Exclusions will be saved now and applied to stored snapshots on a successful restart.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Apply Exclusions") {
                            model.applyBlocklist(apps: flags.draftApps, domains: flags.draftDomains)
                            flags.automationResults = [:]
                        }
                        .disabled(flags.draftApps == preferences.apps && flags.draftDomains == preferences.domains)
                        Button("Clear All Snapshots…", role: .destructive) { flags.confirmClear = true }
                            .disabled(!model.storageAvailable)
                    }.padding(6)
                }
            }.padding(20)
        }
        .frame(width: 500, height: 620)
        .onReceive(pulse) { _ in flags.trusted = Integrations.accessibilityTrusted }
        .alert("Delete all locally saved workspaces?", isPresented: $flags.confirmClear) {
            Button("Delete Snapshots", role: .destructive) { model.clear() }
            Button("Cancel", role: .cancel) {}
        }
    }
}
