/// An in-flight restore's authorization changes whenever local workspace
/// data is cleared or the user applies a new set of exclusions.
public struct RestoreRunGate {
    public struct Ticket: Equatable {
        fileprivate let generation: UInt64
    }

    private var generation: UInt64 = 0
    public init() {}

    public func issue() -> Ticket { Ticket(generation: generation) }

    public mutating func invalidate() { generation &+= 1 }

    public func isCurrent(_ ticket: Ticket) -> Bool { ticket.generation == generation }

    /// Never return the snapshot copy originally captured by a confirmation UI.
    public func suggestedSnapshot(
        ticket: Ticket, expectedRoot: String, activeRoot: String?,
        current: ProjectSnapshot?, suggestionsEnabled: Bool
    ) -> ProjectSnapshot? {
        guard isCurrent(ticket), suggestionsEnabled, activeRoot == expectedRoot,
              let current, current.root == expectedRoot else { return nil }
        return current
    }
}
