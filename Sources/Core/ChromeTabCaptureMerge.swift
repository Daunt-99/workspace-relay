public enum ChromeTabCaptureMerge {
    public static func tabsForObservedProject(
        previous: [SavedTab], attributed: [SavedTab], complete: Bool,
        eligibleTabCount: Int, blocklist: CaptureBlocklist
    ) -> [SavedTab] {
        guard blocklist.allows(app: CaptureBlocklist.chrome) else { return [] }
        let candidate: [SavedTab]
        if !complete {
            candidate = previous
        } else if eligibleTabCount == 0 || !attributed.isEmpty {
            candidate = attributed
        } else {
            // Tabs exist, but weak attribution is not proof that a project has no tabs.
            candidate = previous
        }
        return candidate.filter { blocklist.allows(url: $0.url) }
    }
}
