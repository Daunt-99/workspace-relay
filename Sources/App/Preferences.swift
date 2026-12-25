import Combine
import Foundation
import WorkspaceCore

@MainActor
final class Preferences: ObservableObject {
    @Published var apps: String { didSet { defaults.set(apps, forKey: "blockedApps") } }
    @Published var domains: String { didSet { defaults.set(domains, forKey: "blockedDomains") } }
    @Published var snapshotSeconds: Double { didSet { defaults.set(snapshotSeconds, forKey: "snapshotSeconds") } }
    @Published var hotkey: String { didSet { defaults.set(hotkey, forKey: "hotkey") } }
    @Published var suggestions: Bool { didSet { defaults.set(suggestions, forKey: "suggestions") } }
    @Published var paused: Bool { didSet { defaults.set(paused, forKey: "paused") } }
    @Published var onboarded: Bool { didSet { defaults.set(onboarded, forKey: "onboarded") } }
    private let defaults = UserDefaults.standard

    init() {
        let d = UserDefaults.standard
        apps = d.string(forKey: "blockedApps") ?? ""
        domains = d.string(forKey: "blockedDomains") ?? ""
        snapshotSeconds = d.object(forKey: "snapshotSeconds") as? Double ?? 30
        hotkey = d.string(forKey: "hotkey") ?? "R"
        suggestions = d.object(forKey: "suggestions") as? Bool ?? true
        paused = d.bool(forKey: "paused")
        onboarded = d.bool(forKey: "onboarded")
    }

    var blocklist: CaptureBlocklist {
        func lines(_ s: String) -> [String] { s.components(separatedBy: CharacterSet(charactersIn: ",\n")) }
        return CaptureBlocklist(apps: lines(apps), domains: lines(domains))
    }
}
