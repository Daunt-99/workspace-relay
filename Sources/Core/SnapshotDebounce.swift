import Foundation

/// A trailing debounce with a maximum dirty age. Updates still require a real
/// workspace change; this type does not schedule new writes on its own.
public struct SnapshotDebounce {
    private var firstDirty: Date
    private var lastChange: Date

    public init(at date: Date) {
        firstDirty = date
        lastChange = date
    }

    public mutating func recordChange(at date: Date) {
        // Restart this window if the system clock moved backwards.
        if date < lastChange { firstDirty = date }
        lastChange = date
    }

    public func ready(at date: Date, quietSeconds: TimeInterval) -> Bool {
        let quiet = max(1, quietSeconds)
        let maxDirty = max(60, quiet * 3)
        return date.timeIntervalSince(lastChange) >= quiet || date.timeIntervalSince(firstDirty) >= maxDirty
    }
}
