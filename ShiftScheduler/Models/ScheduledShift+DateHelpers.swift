import Foundation

extension ScheduledShift {
    /// Checks if the shift STARTS on the given date
    /// For multi-day shifts, only returns true if the shift's start date matches the target date
    /// This is different from occursOn() which returns true for all dates the shift spans
    func startsOn(date targetDate: Date) -> Bool {
        let calendar = Calendar.current
        let targetDay = calendar.startOfDay(for: targetDate)
        let startDay = calendar.startOfDay(for: date)

        return targetDay == startDay
    }

    /// Checks if the shift occurs on the given date
    /// For multi-day shifts, returns true if the date falls within the shift's date range
    func occursOn(date targetDate: Date) -> Bool {
        let calendar = Calendar.current
        let targetDay = calendar.startOfDay(for: targetDate)
        let startDay = calendar.startOfDay(for: date)
        let endDay = calendar.startOfDay(for: endDate)

        // Check if targetDay is between startDay and endDay (inclusive)
        return targetDay >= startDay && targetDay <= endDay
    }

    /// Returns all calendar dates that this shift occupies
    /// For example, a shift from Nov 10 11 PM to Nov 11 7 AM returns [Nov 10, Nov 11]
    func affectedDates() -> [Date] {
        let calendar = Calendar.current
        let startDay = calendar.startOfDay(for: date)
        let endDay = calendar.startOfDay(for: endDate)

        var dates: [Date] = []
        var currentDay = startDay

        while currentDay <= endDay {
            dates.append(currentDay)
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: currentDay) else {
                break
            }
            currentDay = nextDay
        }

        return dates
    }

    /// Checks if this shift overlaps with another shift based on date-time ranges
    /// Returns true if the actual start/end DateTimes intersect
    ///
    /// **Special Case for All-Day Shifts:**
    /// An all-day shift only overlaps with shifts that START on the same day.
    /// This allows overnight shifts from the previous day to extend into an "Off" day.
    ///
    /// Examples:
    /// - ✅ Valid: Nov 11 Night (11 PM - 7 AM) + Nov 12 Off (all-day)
    /// - ❌ Invalid: Nov 12 Off (all-day) + Nov 12 Night (11 PM - 7 AM)
    func overlaps(with other: ScheduledShift) -> Bool {
        // Special case: all-day shifts only overlap with shifts that START on the same day
        // A variable-time type without times of its own is treated as all-day
        if let thisType = self.shiftType, thisType.duration.startTime == nil {
            // This shift is all-day, check if other shift starts on the same day
            let thisDay = Calendar.current.startOfDay(for: self.date)
            let otherDay = Calendar.current.startOfDay(for: other.date)
            return thisDay == otherDay
        }

        if let otherType = other.shiftType, otherType.duration.startTime == nil {
            // Other shift is all-day, check if this shift starts on the same day
            let thisDay = Calendar.current.startOfDay(for: self.date)
            let otherDay = Calendar.current.startOfDay(for: other.date)
            return thisDay == otherDay
        }

        // Regular overlap check for scheduled shifts
        let thisStart = actualStartDateTime()
        let thisEnd = actualEndDateTime()
        let otherStart = other.actualStartDateTime()
        let otherEnd = other.actualEndDateTime()

        // Two date ranges overlap if: thisStart < otherEnd AND thisEnd > otherStart
        return thisStart < otherEnd && thisEnd > otherStart
    }

    /// Finds the first shift in the collection that overlaps with this shift
    /// Returns nil if no overlaps found
    /// Useful for checking if a new shift can be added without conflicts
    func findOverlap(in shifts: [ScheduledShift]) -> ScheduledShift? {
        for shift in shifts {
            if self.overlaps(with: shift) {
                return shift
            }
        }
        return nil
    }

    /// Finds any pair of overlapping shifts in the collection
    /// Returns the pair if found, or nil if no overlaps
    /// Useful for validating that a collection of shifts has no conflicts
    static func findOverlappingPair(in shifts: [ScheduledShift]) -> (ScheduledShift, ScheduledShift)? {
        for i in 0..<shifts.count {
            for j in (i+1)..<shifts.count {
                if shifts[i].overlaps(with: shifts[j]) {
                    return (shifts[i], shifts[j])
                }
            }
        }
        return nil
    }

    /// Returns the actual start date-time by combining date with shift's start time
    /// For all-day shifts, returns the start of the day
    func actualStartDateTime() -> Date {
        guard let shiftType = shiftType else {
            return Calendar.current.startOfDay(for: date)
        }

        switch shiftType.duration {
        case .allDay, .variable:
            return Calendar.current.startOfDay(for: date)
        case .scheduled(let from, _):
            return from.toDate(on: date)
        }
    }

    /// Returns the actual end date-time by combining endDate with shift's end time
    /// For all-day shifts, returns the end of the day
    func actualEndDateTime() -> Date {
        guard let shiftType = shiftType else {
            // For shifts without type, return end of the end date
            return Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: endDate)) ?? endDate
        }

        switch shiftType.duration {
        case .allDay, .variable:
            // All-day shift ends at the start of the next day
            return Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: endDate)) ?? endDate
        case .scheduled(_, let to):
            return to.toDate(on: endDate)
        }
    }
}
