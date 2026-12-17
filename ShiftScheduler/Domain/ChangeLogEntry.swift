import Foundation

/// Value-type model for persisting change log entries
struct ChangeLogEntry: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let timestamp: Date
    let userId: UUID
    let userDisplayName: String
    let changeType: ChangeType
    let scheduledShiftDate: Date
    let oldShiftSnapshot: ShiftSnapshot?
    let newShiftSnapshot: ShiftSnapshot?
    /// Where a `.dateChanged` shift moved to. Nil for every other change, and in
    /// entries saved before date changes existed.
    let newScheduledShiftDate: Date?
    let reason: String?

    init(
        id: UUID = UUID(),
        timestamp: Date,
        userId: UUID,
        userDisplayName: String,
        changeType: ChangeType,
        scheduledShiftDate: Date,
        oldShiftSnapshot: ShiftSnapshot? = nil,
        newShiftSnapshot: ShiftSnapshot? = nil,
        newScheduledShiftDate: Date? = nil,
        reason: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.userId = userId
        self.userDisplayName = userDisplayName
        self.changeType = changeType
        self.scheduledShiftDate = scheduledShiftDate
        self.oldShiftSnapshot = oldShiftSnapshot
        self.newShiftSnapshot = newShiftSnapshot
        self.newScheduledShiftDate = newScheduledShiftDate
        self.reason = reason
    }
}
