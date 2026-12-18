import Foundation

/// Protocol for calendar operations in Redux middleware
/// Handles loading shifts from EventKit and calendar authorization
protocol CalendarServiceProtocol: Sendable {
    /// Check if app has calendar access authorization
    func isCalendarAuthorized() async throws -> Bool

    /// Request calendar access from user
    func requestCalendarAccess() async throws -> Bool

    /// Load scheduled shifts from calendar for a given date range
    func loadShifts(from startDate: Date, to endDate: Date) async throws -> [ScheduledShift]

    /// Load shifts for the next 30 days from today
    func loadShiftsForNext30Days() async throws -> [ScheduledShift]

    /// Load shifts for the current month
    func loadShiftsForCurrentMonth() async throws -> [ScheduledShift]

    /// Load shifts for an extended range (6 months before and after today)
    /// This is useful for calendar views that allow navigation to past/future months
    func loadShiftsForExtendedRange() async throws -> [ScheduledShift]

    /// Load one shift by its calendar event identifier, whatever its date.
    /// - Returns: nil when no shift event in the app's calendar has this identifier
    func loadShift(eventIdentifier: String) async throws -> ScheduledShift?

    /// Load shifts centered around a specific month (for sliding window)
    /// - Parameters:
    ///   - pivotMonth: The month to center the data range around
    ///   - monthOffset: Number of months before and after pivot month to load (default: 6)
    /// - Returns: Tuple of shifts and the actual date range loaded (rangeStart, rangeEnd)
    func loadShiftsAroundMonth(_ pivotMonth: Date, monthOffset: Int) async throws -> (shifts: [ScheduledShift], rangeStart: Date, rangeEnd: Date)

    /// Load raw shift data (ScheduledShiftData) from EventKit for a date range
    /// This returns data before conversion to domain objects
    func loadShiftData(from startDate: Date, to endDate: Date) async throws -> [ScheduledShiftData]

    /// Load raw shift data for today only
    func loadShiftDataForToday() async throws -> [ScheduledShiftData]

    /// Load raw shift data for tomorrow only
    func loadShiftDataForTomorrow() async throws -> [ScheduledShiftData]

    /// Create a new all-day shift event in the calendar
    /// - Parameters:
    ///   - date: The date for the shift (all-day event)
    ///   - shiftType: The shift type to create
    ///   - notes: Optional notes for the event
    /// - Returns: ScheduledShift with the EventKit event identifier
    /// - Throws: CalendarError if creation fails or duplicate shift exists
    func createShiftEvent(date: Date, shiftType: ShiftType, notes: String?) async throws -> ScheduledShift

    /// Update an existing shift event in the calendar with a new shift type
    /// - Parameters:
    ///   - eventIdentifier: The EventKit event identifier of the shift to update
    ///   - newShiftType: The new shift type to apply
    ///   - date: The date of the shift being updated
    /// - Throws: CalendarError if the event cannot be found or update fails
    func updateShiftEvent(eventIdentifier: String, newShiftType: ShiftType, date: Date) async throws -> Void

    /// Change the start and end time of a variable-time ("Project") shift,
    /// keeping its shift type, notes and sick status.
    /// An end earlier than the start means the shift ends the next day.
    /// - Throws: ScheduleError.overlappingShifts if the new times overlap another shift,
    ///   ScheduleError.invalidShiftData if the shift's type has fixed times or the times are equal
    func updateShiftTimes(eventIdentifier: String, from start: HourMinuteTime, to end: HourMinuteTime) async throws -> Void

    /// Move a shift to another date, keeping its type, times, notes and sick status.
    /// - Throws: ScheduleError.overlappingShifts if it would overlap a shift on the new date
    func moveShift(eventIdentifier: String, to date: Date) async throws -> Void

    /// Delete a shift event from the calendar
    /// - Parameter eventIdentifier: The EventKit event identifier of the shift to delete
    /// - Throws: ScheduleError if deletion fails
    func deleteShiftEvent(eventIdentifier: String) async throws -> Void

    /// Delete multiple shift events from the calendar in a batch
    /// - Parameter eventIdentifiers: Array of EventKit event identifiers to delete
    /// - Returns: The number of events successfully deleted
    /// - Throws: ScheduleError if authorization fails; partial deletions continue on individual errors
    func deleteMultipleShiftEvents(_ eventIdentifiers: [String]) async throws -> Int

    /// Updates all calendar events created from the given ShiftType with updated ShiftType data
    /// - Parameter shiftType: The updated ShiftType to cascade to existing calendar events
    /// - Returns: The number of events that were updated
    /// - Throws: CalendarServiceError if calendar is not authorized or updates fail
    func updateEventsWithShiftType(_ shiftType: ShiftType) async throws -> Int

    /// Update shift notes in an existing calendar event
    /// - Parameters:
    ///   - eventIdentifier: The EventKit event identifier of the shift to update
    ///   - notes: The new notes to set (empty string clears notes)
    /// - Throws: CalendarError if the event cannot be found or update fails
    func updateShiftNotes(eventIdentifier: String, notes: String) async throws -> Void

    /// Resync all calendar events with current shift type formatting
    /// Updates event titles and locations to match current shift type data (symbol and address)
    /// - Returns: Tuple of (updated count, total count) for user feedback
    /// - Throws: CalendarServiceError if calendar is not authorized or updates fail
    func resyncAllCalendarEvents() async throws -> (updated: Int, total: Int)

    /// Mark or unmark a shift as a sick day
    /// - Parameters:
    ///   - eventIdentifier: The EventKit event identifier of the shift to mark
    ///   - isSickDay: Whether the shift is being marked as sick (true) or unmarked (false)
    ///   - reason: Optional reason for marking shift as sick
    /// - Throws: CalendarServiceError if the event cannot be found or update fails
    func markShiftAsSick(eventIdentifier: String, isSickDay: Bool, reason: String?) async throws -> Void

    /// Reconstruct `ShiftType` / `Location` templates from existing calendar events.
    ///
    /// Used to recover from a lost local JSON cache: the app's calendar events
    /// encode the shift-type id, symbol, title, times, and location, which is
    /// enough to re-link orphaned events. Best-effort — descriptions are not
    /// recoverable.
    /// - Throws: `CalendarServiceError.notAuthorized` if calendar access is denied.
    func recoverShiftTypeData() async throws -> CalendarShiftTypeRecovery.Result

    /// Calendars the user can audit the app calendar against (excludes the app calendar itself)
    /// - Throws: `CalendarServiceError.notAuthorized` if calendar access is denied.
    func availableCalendars() async throws -> [CalendarAudit.AuditCalendar]

    /// Raw events from another calendar for the days `startDate` through `endDate` (both inclusive)
    /// - Throws: `CalendarServiceError.notAuthorized` if calendar access is denied, or
    ///   `CalendarServiceError.eventConversionFailed` if the calendar no longer exists.
    func loadCalendarEvents(calendarIdentifier: String, from startDate: Date, through endDate: Date) async throws -> [CalendarAudit.ExternalEvent]
}

extension CalendarServiceProtocol {
    /// Carries out one undo or redo step worked out by `ShiftHistory`.
    func apply(_ mutation: CalendarMutation) async throws {
        switch mutation {
        case .create(let date, let shiftType):
            _ = try await createShiftEvent(date: date, shiftType: shiftType, notes: nil)
        case .update(let shift, let shiftType):
            try await updateShiftEvent(eventIdentifier: shift.eventIdentifier, newShiftType: shiftType, date: shift.date)
        case .retime(let shift, let start, let end):
            try await updateShiftTimes(eventIdentifier: shift.eventIdentifier, from: start, to: end)
        case .delete(let shift):
            try await deleteShiftEvent(eventIdentifier: shift.eventIdentifier)
        case .move(let shift, let date):
            try await moveShift(eventIdentifier: shift.eventIdentifier, to: date)
        }
    }

    /// Works out the calendar change that undoes or redoes `entry`, from the
    /// shifts around its day and the current shift types.
    func historyMutation(
        for entry: ChangeLogEntry,
        direction: ShiftHistory.Direction,
        shiftTypes: [ShiftType]
    ) async throws -> Result<CalendarMutation, ShiftHistory.PlanError> {
        let calendar = Calendar.current
        // A date change touches two days; load around both
        let days = [entry.scheduledShiftDate, entry.newScheduledShiftDate].compactMap { $0 }.map(calendar.startOfDay(for:))
        let first = days.min() ?? calendar.startOfDay(for: entry.scheduledShiftDate)
        let last = days.max() ?? first
        let start = calendar.date(byAdding: .day, value: -1, to: first) ?? first
        let end = calendar.date(byAdding: .day, value: 2, to: last) ?? last
        let shifts = try await loadShifts(from: start, to: end)
        return ShiftHistory.mutation(for: entry, direction: direction, shifts: shifts, shiftTypes: shiftTypes, calendar: calendar)
    }
}
