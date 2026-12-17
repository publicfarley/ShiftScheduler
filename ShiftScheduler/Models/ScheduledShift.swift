import Foundation

struct ScheduledShift: Identifiable, Equatable, Sendable {
    let id: UUID
    let eventIdentifier: String
    let shiftType: ShiftType?
    let date: Date
    let endDate: Date
    let notes: String?
    let isSickDay: Bool
    let reason: String?
    /// True when this shift's times were chosen for it alone (a variable-time
    /// "Project" shift). `shiftType.duration` then holds this shift's own times.
    let hasCustomTimes: Bool

    init(id: UUID = UUID(), eventIdentifier: String, shiftType: ShiftType?, date: Date, endDate: Date? = nil, notes: String? = nil, isSickDay: Bool = false, reason: String? = nil, hasCustomTimes: Bool = false) {
        self.id = id
        self.hasCustomTimes = hasCustomTimes
        self.eventIdentifier = eventIdentifier
        self.shiftType = shiftType
        self.date = date
        self.notes = notes
        self.isSickDay = isSickDay
        self.reason = reason

        // Calculate endDate based on shift type if not explicitly provided
        if let providedEndDate = endDate {
            self.endDate = providedEndDate
        } else if let shiftType = shiftType, shiftType.duration.spansNextDay {
            self.endDate = Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date
        } else {
            // Default to same day for backward compatibility
            self.endDate = date
        }
    }

    init(from shiftData: ScheduledShiftData, shiftType: ShiftType?) {
        self.id = UUID()
        self.eventIdentifier = shiftData.eventIdentifier
        // A variable-time shift type takes this shift's own times from its event
        if let shiftType, shiftType.hasVariableTimes, let times = shiftData.eventTimes {
            self.shiftType = shiftType.withTimes(from: times.from, to: times.to)
            self.hasCustomTimes = true
        } else {
            self.shiftType = shiftType
            self.hasCustomTimes = false
        }
        self.date = shiftData.startDate
        self.notes = shiftData.notes
        self.isSickDay = shiftData.isSickDay
        self.reason = shiftData.reason
        self.endDate = shiftData.endDate
    }

    /// True when this shift's start and end times can be set on their own:
    /// its shift type is a variable-time ("Project") type.
    var canEditTimes: Bool {
        hasCustomTimes || shiftType?.hasVariableTimes == true
    }

    /// Number of calendar days this shift spans (1 for same-day, 2 for overnight)
    var spansDays: Int {
        let calendar = Calendar.current
        let startDay = calendar.startOfDay(for: date)
        let endDay = calendar.startOfDay(for: endDate)
        let components = calendar.dateComponents([.day], from: startDay, to: endDay)
        return (components.day ?? 0) + 1
    }

    static func == (lhs: ScheduledShift, rhs: ScheduledShift) -> Bool {
        return lhs.id == rhs.id &&
               lhs.eventIdentifier == rhs.eventIdentifier &&
               lhs.shiftType?.id == rhs.shiftType?.id &&
               lhs.shiftType?.duration == rhs.shiftType?.duration &&
               lhs.hasCustomTimes == rhs.hasCustomTimes &&
               lhs.date == rhs.date &&
               lhs.endDate == rhs.endDate &&
               lhs.notes == rhs.notes &&
               lhs.isSickDay == rhs.isSickDay &&
               lhs.reason == rhs.reason
    }
}
