import Foundation
import EventKit
import OSLog

private let logger = Logger(subsystem: "com.shiftscheduler.redux.services", category: "CalendarService")

/// Production implementation of CalendarServiceProtocol
/// Uses EventKit to access calendar data and load shifts
final class CalendarService: CalendarServiceProtocol, @unchecked Sendable {
    private let eventStore = EKEventStore()
    private let shiftTypeRepository: ShiftTypeRepository

    /// The app-specific calendar name (matches the bundle identifier)
    private let appCalendarName = "functioncraft.ShiftScheduler"

    init(shiftTypeRepository: ShiftTypeRepository? = nil) {
        self.shiftTypeRepository = shiftTypeRepository ?? ShiftTypeRepository()
    }

    // MARK: - Calendar Management

    /// Gets or creates the app-specific calendar for storing shift events
    /// The calendar name matches the app's bundle identifier
    private func getOrCreateAppCalendar() throws -> EKCalendar {
        // First, check if the calendar already exists
        let calendars = eventStore.calendars(for: .event)
        if let existingCalendar = calendars.first(where: { $0.title == appCalendarName }) {
            logger.debug("Found existing app calendar: \(self.appCalendarName)")
            return existingCalendar
        }

        // Calendar doesn't exist, create it
        logger.debug("Creating new app calendar: \(self.appCalendarName)")
        let newCalendar = EKCalendar(for: .event, eventStore: eventStore)
        newCalendar.title = appCalendarName

        // Set the calendar source (iCloud or local)
        // Prefer iCloud if available, fallback to local
        if let iCloudSource = eventStore.sources.first(where: { $0.sourceType == .calDAV }) {
            newCalendar.source = iCloudSource
            logger.debug("Using iCloud source for app calendar")
        } else if let localSource = eventStore.sources.first(where: { $0.sourceType == .local }) {
            newCalendar.source = localSource
            logger.debug("Using local source for app calendar")
        } else {
            throw CalendarServiceError.eventConversionFailed("No calendar source available")
        }

        // Save the new calendar
        do {
            try eventStore.saveCalendar(newCalendar, commit: true)
            logger.debug("Successfully created app calendar: \(self.appCalendarName)")
            return newCalendar
        } catch {
            logger.error("Failed to create app calendar: \(error.localizedDescription)")
            throw CalendarServiceError.eventConversionFailed("Failed to create app calendar: \(error.localizedDescription)")
        }
    }

    // MARK: - CalendarServiceProtocol Implementation

    func isCalendarAuthorized() async throws -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .authorized, .fullAccess:
            return true
        default:
            return false
        }
    }

    func requestCalendarAccess() async throws -> Bool {
        let status = EKEventStore.authorizationStatus(for: .event)

        if status == .fullAccess {
            return true
        }

        let hasAccess = try await eventStore.requestFullAccessToEvents()
        // logger.debug("Calendar access requested: \(hasAccess)")
        return hasAccess
    }

    func loadShifts(from startDate: Date, to endDate: Date) async throws -> [ScheduledShift] {
        logger.debug("Loading shifts from \(startDate.formatted()) to \(endDate.formatted())")

        // Check authorization
        guard try await isCalendarAuthorized() else {
            logger.error("Calendar not authorized")
            throw CalendarServiceError.notAuthorized
        }

        // Get or create the app-specific calendar
        let appCalendar = try getOrCreateAppCalendar()

        // Fetch events only from the app-specific calendar
        let predicate = eventStore.predicateForEvents(withStart: startDate, end: endDate, calendars: [appCalendar])
        let events = eventStore.events(matching: predicate)

        logger.debug("Loaded \(events.count) events from calendar")

        // Convert events to scheduled shifts
        var shifts: [ScheduledShift] = []
        let shiftTypes = try await shiftTypeRepository.fetchAll()

        for event in events {
            guard let shift = convertEventToShift(event, shiftTypes: shiftTypes) else {
                logger.debug("Failed to convert event: \(event.title)")
                continue
            }
            shifts.append(shift)
        }

        logger.debug("Converted to \(shifts.count) scheduled shifts")
        return shifts.sorted { $0.date < $1.date }
    }

    func loadShiftsForNext30Days() async throws -> [ScheduledShift] {
        let startDate = Calendar.current.startOfDay(for: Date())
        let endDate = Calendar.current.date(byAdding: .day, value: 30, to: startDate) ?? startDate

        return try await loadShifts(from: startDate, to: endDate)
    }

    func loadShiftsForCurrentMonth() async throws -> [ScheduledShift] {
        let today = Date()
        guard let startDate = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: today)),
              let endDate = Calendar.current.date(byAdding: DateComponents(month: 1), to: startDate) else {
            throw CalendarServiceError.dateCalculationFailed
        }

        return try await loadShifts(from: startDate, to: endDate)
    }

    func loadShiftsForExtendedRange() async throws -> [ScheduledShift] {
        let today = Date()
        guard let startDate = Calendar.current.date(byAdding: DateComponents(month: -6), to: today),
              let endDate = Calendar.current.date(byAdding: DateComponents(month: 6), to: today) else {
            throw CalendarServiceError.dateCalculationFailed
        }

        logger.debug("Loading shifts for extended range: \(startDate.formatted()) to \(endDate.formatted())")
        return try await loadShifts(from: startDate, to: endDate)
    }

    func loadShift(eventIdentifier: String) async throws -> ScheduledShift? {
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }
        let appCalendar = try getOrCreateAppCalendar()
        // Only events in the app's own calendar are shifts
        guard let event = eventStore.event(withIdentifier: eventIdentifier),
              event.calendar?.calendarIdentifier == appCalendar.calendarIdentifier else {
            return nil
        }
        return convertEventToShift(event, shiftTypes: try await shiftTypeRepository.fetchAll())
    }

    func loadShiftsAroundMonth(_ pivotMonth: Date, monthOffset: Int = 6) async throws -> (shifts: [ScheduledShift], rangeStart: Date, rangeEnd: Date) {
        // Get the start of the pivot month
        let pivotStart = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: pivotMonth)) ?? pivotMonth

        guard let startDate = Calendar.current.date(byAdding: .month, value: -monthOffset, to: pivotStart),
              let endDate = Calendar.current.date(byAdding: .month, value: monthOffset + 1, to: pivotStart) else {
            throw CalendarServiceError.dateCalculationFailed
        }

        logger.debug("Loading shifts around month \(pivotMonth.formatted(.dateTime.year().month())) (±\(monthOffset) months): \(startDate.formatted()) to \(endDate.formatted())")

        let shifts = try await loadShifts(from: startDate, to: endDate)

        return (shifts: shifts, rangeStart: startDate, rangeEnd: endDate)
    }

    /// Load shift data (before conversion to domain objects) for a date range
    /// Returns ScheduledShiftData which contains raw EventKit information
    func loadShiftData(from startDate: Date, to endDate: Date) async throws -> [ScheduledShiftData] {
        // Check authorization
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        // Get or create the app-specific calendar
        let appCalendar = try getOrCreateAppCalendar()

        // Fetch events only from the app-specific calendar
        let predicate = eventStore.predicateForEvents(withStart: startDate, end: endDate, calendars: [appCalendar])
        let events = eventStore.events(matching: predicate)

        // Convert events to ScheduledShiftData (reification step)
        var shiftDataArray: [ScheduledShiftData] = []

        for event in events {
            guard let shiftData = convertEventToShiftData(event) else {
                continue
            }
            shiftDataArray.append(shiftData)
        }

        return shiftDataArray.sorted { $0.startDate < $1.startDate }
    }

    /// Load shift data for today only
    func loadShiftDataForToday() async throws -> [ScheduledShiftData] {
        let today = Calendar.current.startOfDay(for: Date())
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today

        return try await loadShiftData(from: today, to: tomorrow)
    }

    /// Load shift data for tomorrow only
    func loadShiftDataForTomorrow() async throws -> [ScheduledShiftData] {
        let today = Calendar.current.startOfDay(for: Date())
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        let dayAfterTomorrow = Calendar.current.date(byAdding: .day, value: 1, to: tomorrow) ?? tomorrow

        return try await loadShiftData(from: tomorrow, to: dayAfterTomorrow)
    }

    func createShiftEvent(date: Date, shiftType: ShiftType, notes: String?) async throws -> ScheduledShift {
        logger.debug("Creating shift event for \(shiftType.title) on \(date.formatted())")
        try Self.requireTimes(shiftType)

        // Check authorization
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        // Check for overlapping shifts using date-time range intersection
        // This properly handles multi-day shifts (e.g., overnight shifts)
        let startDate = Calendar.current.startOfDay(for: date)

        // Load shifts that might overlap (check broader range for multi-day shifts)
        let rangeStart = Calendar.current.date(byAdding: .day, value: -1, to: startDate) ?? startDate
        let rangeEnd = Calendar.current.date(byAdding: .day, value: 2, to: startDate) ?? startDate

        let existingShifts = try await loadShifts(from: rangeStart, to: rangeEnd)

        // Calculate endDate for the new shift based on whether it spans next day
        let calculatedEndDate: Date
        if shiftType.duration.spansNextDay {
            calculatedEndDate = Calendar.current.date(byAdding: .day, value: 1, to: startDate) ?? startDate
        } else {
            calculatedEndDate = startDate
        }

        // Create a temporary shift object to check for overlaps
        let newShift = ScheduledShift(
            id: UUID(),
            eventIdentifier: "",
            shiftType: shiftType,
            date: startDate,
            endDate: calculatedEndDate
        )

        // Check for actual time-based overlaps using shared helper
        if let overlappingShift = newShift.findOverlap(in: existingShifts) {
            let shiftTitles = [overlappingShift.shiftType?.title].compactMap { $0 }
            logger.warning("Shift overlap detected: \(shiftType.title) overlaps with \(overlappingShift.shiftType?.title ?? "Unknown")")
            throw ScheduleError.overlappingShifts(date: startDate, existingShifts: shiftTitles)
        }

        // Create event with correct timing based on shift duration
        let event = EKEvent(eventStore: eventStore)
        event.title = "\(shiftType.symbol): \(shiftType.title)"
        event.location = "\(shiftType.location.name): \(formatAddress(shiftType.location.address))"
        event.notes = shiftType.id.uuidString  // Store shift type ID in notes for later retrieval

        // Configure event dates using shared helper
        configureEventDates(event, shiftType: shiftType, baseDate: startDate)

        if let additionalNotes = notes, !additionalNotes.isEmpty {
            event.notes = (event.notes ?? "") + "\n---\n" + additionalNotes
            logger.debug("Shift has notes: \(additionalNotes)")
        }

        logger.debug("Event notes before save: \(event.notes ?? "nil")")

        // Get or create the app-specific calendar
        let appCalendar = try getOrCreateAppCalendar()

        // Save event to the app-specific calendar
        event.calendar = appCalendar
        do {
            try eventStore.save(event, span: .thisEvent)
            logger.debug("Event saved successfully with identifier: \(event.eventIdentifier)")
        } catch {
            logger.error("Failed to save event: \(error.localizedDescription)")
            throw ScheduleError.calendarEventCreationFailed(error.localizedDescription)
        }

        // Return the created shift with proper endDate
        // Calculate endDate based on whether the shift spans next day
        let calculatedEndDate2: Date
        if shiftType.duration.spansNextDay {
            calculatedEndDate2 = Calendar.current.date(byAdding: .day, value: 1, to: startDate) ?? startDate
        } else {
            calculatedEndDate2 = startDate
        }

        let shift = ScheduledShift(
            id: UUID(),
            eventIdentifier: event.eventIdentifier,
            shiftType: shiftType,
            date: startDate,
            endDate: calculatedEndDate2
        )

        return shift
    }

    func updateShiftEvent(eventIdentifier: String, newShiftType: ShiftType, date: Date) async throws {
        try Self.requireTimes(newShiftType)

        // Check authorization
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        // Fetch the event by identifier
        guard let event = eventStore.event(withIdentifier: eventIdentifier) else {
            throw CalendarServiceError.eventConversionFailed("Event with identifier \(eventIdentifier) not found")
        }

        // Check for overlapping shifts using date-time range intersection (excluding the current shift being updated)
        // This properly handles multi-day shifts (e.g., overnight shifts)
        let startDate = Calendar.current.startOfDay(for: date)

        // Load shifts that might overlap (check broader range for multi-day shifts)
        let rangeStart = Calendar.current.date(byAdding: .day, value: -1, to: startDate) ?? startDate
        let rangeEnd = Calendar.current.date(byAdding: .day, value: 2, to: startDate) ?? startDate

        let existingShifts = try await loadShifts(from: rangeStart, to: rangeEnd)
        let otherShifts = existingShifts.filter { $0.eventIdentifier != eventIdentifier }

        // Calculate endDate for the updated shift based on whether it spans next day
        let calculatedEndDate: Date
        if newShiftType.duration.spansNextDay {
            calculatedEndDate = Calendar.current.date(byAdding: .day, value: 1, to: startDate) ?? startDate
        } else {
            calculatedEndDate = startDate
        }

        // Create a temporary shift object to check for overlaps
        let updatedShift = ScheduledShift(
            id: UUID(),
            eventIdentifier: "",
            shiftType: newShiftType,
            date: startDate,
            endDate: calculatedEndDate
        )

        // Check for actual time-based overlaps using shared helper
        if let overlappingShift = updatedShift.findOverlap(in: otherShifts) {
            let shiftTitles = [overlappingShift.shiftType?.title].compactMap { $0 }
            logger.warning("Shift overlap detected: \(newShiftType.title) overlaps with \(overlappingShift.shiftType?.title ?? "Unknown")")
            throw ScheduleError.overlappingShifts(date: startDate, existingShifts: shiftTitles)
        }

        // Update event with new shift type information
        event.title = "\(newShiftType.symbol): \(newShiftType.title)"
        event.location = "\(newShiftType.location.name): \(formatAddress(newShiftType.location.address))"

        // Configure event dates using shared helper
        configureEventDates(event, shiftType: newShiftType, baseDate: startDate)

        // Update the shift type ID in the notes
        // Clear any additional notes since they were associated with the old shift type
        event.notes = newShiftType.id.uuidString

        // Save the updated event
        do {
            try eventStore.save(event, span: .thisEvent)
            logger.debug("Updated shift event \(eventIdentifier) with shift type \(newShiftType.title)")
        } catch {
            throw CalendarServiceError.eventConversionFailed("Failed to save updated event: \(error.localizedDescription)")
        }
    }

    /// A variable-time ("Project") shift type must be given its times before it is scheduled.
    private static func requireTimes(_ shiftType: ShiftType) throws {
        if shiftType.hasVariableTimes {
            throw ScheduleError.invalidShiftData("Choose a start and end time for \(shiftType.title)")
        }
        if let start = shiftType.duration.startTime, let end = shiftType.duration.endTime, start == end {
            throw ScheduleError.invalidShiftData("The start and end time cannot be the same")
        }
    }

    func updateShiftTimes(eventIdentifier: String, from start: HourMinuteTime, to end: HourMinuteTime) async throws {
        logger.debug("Updating times for shift event \(eventIdentifier)")

        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        guard let event = eventStore.event(withIdentifier: eventIdentifier) else {
            throw CalendarServiceError.eventConversionFailed("Event with identifier \(eventIdentifier) not found")
        }

        let startDay = Calendar.current.startOfDay(for: event.startDate)
        let rangeStart = Calendar.current.date(byAdding: .day, value: -1, to: startDay) ?? startDay
        let rangeEnd = Calendar.current.date(byAdding: .day, value: 2, to: startDay) ?? startDay
        let existingShifts = try await loadShifts(from: rangeStart, to: rangeEnd)

        guard let current = existingShifts.first(where: { $0.eventIdentifier == eventIdentifier }),
              let currentType = current.shiftType else {
            throw ScheduleError.shiftNotFound
        }
        guard current.canEditTimes else {
            throw ScheduleError.invalidShiftData("Only a shift whose type has times set per shift can have its times changed")
        }

        let retimedType = currentType.withTimes(from: start, to: end)
        try Self.requireTimes(retimedType)

        // Overlap check against every other shift, so a longer project can't run into the next shift
        let endDay = retimedType.duration.spansNextDay
            ? (Calendar.current.date(byAdding: .day, value: 1, to: startDay) ?? startDay)
            : startDay
        let retimed = ScheduledShift(eventIdentifier: eventIdentifier, shiftType: retimedType, date: startDay, endDate: endDay)
        if let overlapping = retimed.findOverlap(in: existingShifts.filter { $0.eventIdentifier != eventIdentifier }) {
            let titles = [overlapping.shiftType?.title].compactMap { $0 }
            throw ScheduleError.overlappingShifts(date: startDay, existingShifts: titles)
        }

        // Only the dates change: title, location and notes (with sick status) stay as they are
        configureEventDates(event, shiftType: retimedType, baseDate: startDay)

        do {
            try eventStore.save(event, span: .thisEvent)
            logger.debug("Updated times for shift event \(eventIdentifier) to \(retimedType.timeRangeString)")
        } catch {
            throw CalendarServiceError.eventConversionFailed("Failed to save updated times: \(error.localizedDescription)")
        }
    }

    func moveShift(eventIdentifier: String, to date: Date) async throws {
        logger.debug("Moving shift event \(eventIdentifier)")

        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        guard let event = eventStore.event(withIdentifier: eventIdentifier) else {
            throw CalendarServiceError.eventConversionFailed("Event with identifier \(eventIdentifier) not found")
        }

        let calendar = Calendar.current
        let oldDay = calendar.startOfDay(for: event.startDate)
        let newDay = calendar.startOfDay(for: date)
        guard let dayOffset = calendar.dateComponents([.day], from: oldDay, to: newDay).day, dayOffset != 0 else {
            return
        }

        // Shifts around the old day (to find this one) and the new day (to check overlaps)
        let rangeStart = calendar.date(byAdding: .day, value: -1, to: min(oldDay, newDay)) ?? oldDay
        let rangeEnd = calendar.date(byAdding: .day, value: 2, to: max(oldDay, newDay)) ?? newDay
        let existingShifts = try await loadShifts(from: rangeStart, to: rangeEnd)

        guard let current = existingShifts.first(where: { $0.eventIdentifier == eventIdentifier }) else {
            throw ScheduleError.shiftNotFound
        }
        if case .failure(.overlapping(let day, let titles)) = ShiftMove.plan(current, to: newDay, among: existingShifts, calendar: calendar) {
            throw ScheduleError.overlappingShifts(date: day, existingShifts: titles)
        }

        // Whole days, so wall-clock times, all-day status and overnight spans stay the same
        guard let newStart = calendar.date(byAdding: .day, value: dayOffset, to: event.startDate),
              let newEnd = calendar.date(byAdding: .day, value: dayOffset, to: event.endDate) else {
            throw ScheduleError.invalidShiftData("Could not work out the new date")
        }
        event.startDate = newStart
        event.endDate = newEnd

        do {
            try eventStore.save(event, span: .thisEvent)
            logger.debug("Moved shift event \(eventIdentifier) by \(dayOffset) day(s)")
        } catch {
            throw CalendarServiceError.eventConversionFailed("Failed to save moved shift: \(error.localizedDescription)")
        }
    }

    func deleteShiftEvent(eventIdentifier: String) async throws {
        logger.debug("Deleting shift event with identifier: \(eventIdentifier)")

        // Check authorization
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        // Fetch the event by identifier
        guard let event = eventStore.event(withIdentifier: eventIdentifier) else {
            throw ScheduleError.calendarEventDeletionFailed("Event with identifier \(eventIdentifier) not found")
        }

        // Delete the event
        do {
            try eventStore.remove(event, span: .thisEvent)
            logger.debug("Successfully deleted shift event \(eventIdentifier)")
        } catch {
            logger.error("Failed to delete shift event: \(error.localizedDescription)")
            throw ScheduleError.calendarEventDeletionFailed(error.localizedDescription)
        }
    }

    func deleteMultipleShiftEvents(_ eventIdentifiers: [String]) async throws -> Int {
        logger.debug("Deleting \(eventIdentifiers.count) shift events")

        // Check authorization
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        var deletedCount = 0

        for eventIdentifier in eventIdentifiers {
            do {
                // Fetch the event by identifier
                guard let event = eventStore.event(withIdentifier: eventIdentifier) else {
                    logger.warning("Event with identifier \(eventIdentifier) not found, skipping")
                    continue
                }

                // Delete the event
                try eventStore.remove(event, span: .thisEvent)
                deletedCount += 1
                logger.debug("Successfully deleted shift event \(eventIdentifier)")
            } catch {
                logger.error("Failed to delete shift event \(eventIdentifier): \(error.localizedDescription)")
                // Continue with next event instead of throwing (best effort approach)
            }
        }

        logger.debug("Batch delete completed: \(deletedCount) of \(eventIdentifiers.count) events deleted")
        return deletedCount
    }

    /// Updates all calendar events created from the given ShiftType with updated ShiftType data
    /// - Parameter shiftType: The updated ShiftType to cascade to existing calendar events
    /// - Returns: The number of events that were updated
    func updateEventsWithShiftType(_ shiftType: ShiftType) async throws -> Int {
        logger.debug("Updating calendar events with ShiftType: \(shiftType.title) (ID: \(shiftType.id))")

        // Check authorization
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        // Load all shifts in extended range (±6 months from today)
        // This ensures we catch most active/future shifts while being performant
        let shifts = try await loadShiftsForExtendedRange()

        // Find shifts that were created from this shift type
        let affectedShifts = shifts.filter { $0.shiftType?.id == shiftType.id }

        guard !affectedShifts.isEmpty else {
            logger.debug("No calendar events reference ShiftType \(shiftType.id), skipping cascade")
            return 0
        }

        logger.debug("Found \(affectedShifts.count) calendar events to update")

        // Update each affected calendar event
        var updatedCount = 0
        for shift in affectedShifts {
            guard let event = eventStore.event(withIdentifier: shift.eventIdentifier) else {
                logger.warning("Could not find calendar event for shift \(shift.id)")
                continue
            }

            // Update event properties with new ShiftType data
            event.title = "\(shiftType.symbol): \(shiftType.title)"
            event.location = "\(shiftType.location.name): \(formatAddress(shiftType.location.address))"

            // Reconfigure event dates based on new shift type duration.
            // A variable-time type keeps each event's own times.
            if !shiftType.hasVariableTimes {
                let baseDate = Calendar.current.startOfDay(for: shift.date)
                configureEventDates(event, shiftType: shiftType, baseDate: baseDate)
            }

            // Preserve shift type ID in notes (don't override user notes)
            let currentNotes = event.notes ?? ""
            let (_, _, _, userNotes) = extractNotesAndShiftTypeId(from: currentNotes, eventTitle: event.title)

            if let notes = userNotes, !notes.isEmpty {
                event.notes = shiftType.id.uuidString + "\n---\n" + notes
            } else {
                event.notes = shiftType.id.uuidString
            }

            // Save the updated event
            do {
                try eventStore.save(event, span: .thisEvent)
                updatedCount += 1
                logger.debug("Updated calendar event '\(event.title)' for date \(shift.date.formatted())")
            } catch {
                logger.error("Failed to update event \(shift.eventIdentifier): \(error.localizedDescription)")
                // Continue updating other events even if one fails
            }
        }

        logger.debug("Successfully updated \(updatedCount) calendar events")
        return updatedCount
    }

    func updateShiftNotes(eventIdentifier: String, notes: String) async throws {
        logger.debug("Updating notes for shift event with identifier: \(eventIdentifier)")

        // Check authorization
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        // Fetch the event by identifier
        guard let event = eventStore.event(withIdentifier: eventIdentifier) else {
            throw CalendarServiceError.eventConversionFailed("Event with identifier \(eventIdentifier) not found")
        }

        // Extract the shift type ID from current notes
        let currentNotes = event.notes ?? ""
        let (shiftTypeIdString, isSickDay, sickReason, _) = extractNotesAndShiftTypeId(from: currentNotes, eventTitle: event.title)

        // Build metadata with shift type ID, sick day flag and sick reason
        var metadata = shiftTypeIdString
        if isSickDay {
            metadata += "|SICK_DAY:true"
            if let sickReason, !sickReason.isEmpty {
                metadata += "|REASON:\(sickReason)"
            }
        }

        // Update notes while preserving shift type ID, sick day flag and reason
        if notes.isEmpty {
            // If notes are empty, just store the metadata
            event.notes = metadata
        } else {
            // Store both metadata and user notes
            event.notes = metadata + "\n---\n" + notes
        }

        logger.debug("Updated notes to: \(event.notes ?? "nil")")

        // Save the updated event
        do {
            try eventStore.save(event, span: .thisEvent)
            logger.debug("Successfully updated notes for shift event \(eventIdentifier)")
        } catch {
            logger.error("Failed to update shift notes: \(error.localizedDescription)")
            throw CalendarServiceError.eventConversionFailed("Failed to save updated notes: \(error.localizedDescription)")
        }
    }

    func resyncAllCalendarEvents() async throws -> (updated: Int, total: Int) {
        logger.debug("Resyncing all calendar events with current shift type formatting")

        // Check authorization
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        // Load all shift types from repository
        let allShiftTypes = try await shiftTypeRepository.fetchAll()

        guard !allShiftTypes.isEmpty else {
            logger.debug("No shift types found, skipping resync")
            return (updated: 0, total: 0)
        }

        // Update events for each shift type using the existing method
        // This leverages the updateEventsWithShiftType which already handles
        // updating title, location, and other properties for all events
        var totalUpdated = 0
        for shiftType in allShiftTypes {
            let count = try await updateEventsWithShiftType(shiftType)
            totalUpdated += count
        }

        logger.debug("Resync complete: updated \(totalUpdated) calendar events across \(allShiftTypes.count) shift types")
        return (updated: totalUpdated, total: totalUpdated)
    }

    // MARK: - Recovery

    func availableCalendars() async throws -> [CalendarAudit.AuditCalendar] {
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        return eventStore.calendars(for: .event)
            .filter { $0.title != appCalendarName }
            .map { CalendarAudit.AuditCalendar(id: $0.calendarIdentifier, title: $0.title, sourceTitle: $0.source?.title ?? "") }
            .sorted { ($0.sourceTitle, $0.title) < ($1.sourceTitle, $1.title) }
    }

    func loadCalendarEvents(calendarIdentifier: String, from startDate: Date, through endDate: Date) async throws -> [CalendarAudit.ExternalEvent] {
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        guard let calendar = eventStore.calendar(withIdentifier: calendarIdentifier) else {
            throw CalendarServiceError.eventConversionFailed("Calendar not found")
        }

        let rangeStart = Calendar.current.startOfDay(for: startDate)
        let lastDay = Calendar.current.startOfDay(for: endDate)
        guard let rangeEnd = Calendar.current.date(byAdding: .day, value: 1, to: lastDay) else {
            throw CalendarServiceError.dateCalculationFailed
        }

        let predicate = eventStore.predicateForEvents(withStart: rangeStart, end: rangeEnd, calendars: [calendar])
        return eventStore.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .map { CalendarAudit.ExternalEvent(date: Calendar.current.startOfDay(for: $0.startDate), title: $0.title) }
    }

    func recoverShiftTypeData() async throws -> CalendarShiftTypeRecovery.Result {
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        let appCalendar = try getOrCreateAppCalendar()

        // `predicateForEvents` caps the range at ~4 years, so walk 1-year windows
        // across a wide span to catch every event the calendar still holds.
        let now = Date()
        let rangeStart = Calendar.current.date(byAdding: .year, value: -3, to: now) ?? now
        let rangeEnd = Calendar.current.date(byAdding: .year, value: 2, to: now) ?? now

        var recoverable: [RecoverableCalendarEvent] = []
        var windowStart = rangeStart
        while windowStart < rangeEnd {
            let windowEnd = min(
                Calendar.current.date(byAdding: .year, value: 1, to: windowStart) ?? rangeEnd,
                rangeEnd
            )
            let predicate = eventStore.predicateForEvents(withStart: windowStart, end: windowEnd, calendars: [appCalendar])
            for event in eventStore.events(matching: predicate) {
                recoverable.append(RecoverableCalendarEvent(
                    title: event.title ?? "",
                    location: event.location,
                    notes: event.notes,
                    startDate: event.startDate,
                    endDate: event.endDate,
                    isAllDay: event.isAllDay
                ))
            }
            windowStart = windowEnd
        }

        let result = CalendarShiftTypeRecovery.reconstruct(from: recoverable)
        logger.debug("Recovery reconstructed \(result.shiftTypes.count) shift types and \(result.locations.count) locations from \(recoverable.count) events")
        return result
    }

    // MARK: - Private Helpers

    /// Formats a multi-line address for EventKit location field
    /// Replaces newlines with spaces and trims whitespace
    private func formatAddress(_ address: String) -> String {
        address
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Configure event dates based on shift type duration
    /// - Parameters:
    ///   - event: The EKEvent to configure
    ///   - shiftType: The shift type defining the duration
    ///   - baseDate: The base date for the shift (should be start of day)
    private func configureEventDates(_ event: EKEvent, shiftType: ShiftType, baseDate: Date) {
        if shiftType.duration.isAllDay {
            // All-day event
            event.startDate = baseDate
            event.endDate = baseDate  // All-day events: end date is same as start date
            event.isAllDay = true
            logger.debug("Configured as all-day event")
        } else {
            // Scheduled event with specific start and end times
            event.isAllDay = false

            // Extract start and end times from the shift duration
            if let startTime = shiftType.duration.startTime,
               let endTime = shiftType.duration.endTime {
                // Convert HourMinuteTime to actual Date objects on the specified date
                let startDate = startTime.toDate(on: baseDate)
                var endDate = endTime.toDate(on: baseDate)

                // Handle overnight shifts: if end time is before or equal to start time, shift crosses midnight
                // Add one day to the end date in this case (e.g., 10:00 PM - 2:00 AM)
                if endDate <= startDate {
                    endDate = Calendar.current.date(byAdding: .day, value: 1, to: endDate) ?? endDate
                    logger.debug("Configured overnight scheduled event from \(startTime.timeString) to \(endTime.timeString) (next day)")
                } else {
                    logger.debug("Configured scheduled event from \(startTime.timeString) to \(endTime.timeString)")
                }

                event.startDate = startDate
                event.endDate = endDate
            } else {
                // Fallback: if we can't extract times, treat as all-day
                logger.warning("Could not extract times from scheduled shift, falling back to all-day")
                event.startDate = baseDate
                event.endDate = baseDate
                event.isAllDay = true
            }
        }
    }

    /// Extract shift type ID, sick day flag, and user notes from EventKit event notes field
    ///
    /// **Notes Format in EventKit Events:**
    /// The shift type UUID is stored in the first part, optionally followed by a sick day flag
    /// and optional reason, then an optional separator and user notes:
    /// ```
    /// "SHIFT_TYPE_UUID|SICK_DAY:true|REASON:reason text\n---\nuser notes"
    /// ```
    /// or without flags:
    /// ```
    /// "SHIFT_TYPE_UUID\n---\nuser notes"
    /// ```
    /// or just:
    /// ```
    /// "SHIFT_TYPE_UUID"
    /// ```
    ///
    /// **Supported Separators (in priority order):**
    /// 1. `\n---\n` (preferred - newline, three dashes, newline)
    /// 2. `---` (backward compatibility - three dashes only)
    /// 3. `\n--\n` (alternative - newline, two dashes, newline)
    /// 4. ` --- ` (with surrounding spaces)
    ///
    /// **Why the separator format exists:**
    /// - The EventKit notes field is our only way to store the shift type ID reference
    /// - We need to distinguish between the system-managed ID and user-entered notes
    /// - The separator ensures we can extract both pieces of information reliably
    /// - The sick day flag is stored inline with the UUID for atomicity
    ///
    /// **Edge Cases:**
    /// - If no separator is found, the entire notes field is treated as the UUID
    /// - If user enters "---" in their notes, it won't cause issues because we only
    ///   split on the first occurrence of any separator pattern
    /// - Empty notes after the separator are treated as `nil` (no user notes)
    /// - If sick day flag is missing, defaults to `false` (backward compatible)
    ///
    /// - Parameters:
    ///   - notes: The raw notes string from the EventKit event
    ///   - eventTitle: The event title (for logging purposes)
    /// - Returns: A tuple containing the shift type ID string, sick day flag, sick day reason, and optional user notes
    private func extractNotesAndShiftTypeId(from notes: String, eventTitle: String) -> (shiftTypeId: String, isSickDay: Bool, reason: String?, userNotes: String?) {
        var shiftTypeIdString = ""
        var isSickDay = false
        var reason: String? = nil
        var userNotes: String? = nil

        // Try different possible separators
        let possibleSeparators = ["\n---\n", "---", "\n--\n", " --- "]

        var metadataSection = notes

        for separator in possibleSeparators {
            if let separatorRange = notes.range(of: separator) {
                metadataSection = String(notes[..<separatorRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)

                // Extract user notes after separator
                let notesAfterSeparator = String(notes[separatorRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                userNotes = notesAfterSeparator.isEmpty ? nil : notesAfterSeparator

                break
            }
        }

        if metadataSection.isEmpty {
            // No separator found - entire note string should be the metadata
            metadataSection = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Extract shift type ID and sick day flag from metadata section
        // Format: "UUID" or "UUID|SICK_DAY:true" or "UUID|SICK_DAY:true|REASON:text"
        if let pipeRange = metadataSection.range(of: "|SICK_DAY:") {
            shiftTypeIdString = String(metadataSection[..<pipeRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)

            let flagSection = String(metadataSection[pipeRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            // Extract the true/false value (before next pipe or end of string)
            if let nextPipe = flagSection.firstIndex(of: "|") {
                let boolPart = String(flagSection[..<nextPipe]).trimmingCharacters(in: .whitespacesAndNewlines)
                isSickDay = boolPart.lowercased().hasPrefix("true")
            } else {
                isSickDay = flagSection.lowercased().hasPrefix("true")
            }

            // Extract reason if sick day flag is true and REASON: field exists
            if isSickDay, let reasonRange = metadataSection.range(of: "|REASON:") {
                let reasonStart = metadataSection.index(reasonRange.upperBound, offsetBy: 0)
                let remainingText = metadataSection[reasonStart...]

                // Find end of reason (next | or end of string)
                if let endIndex = remainingText.firstIndex(of: "|") {
                    reason = String(remainingText[..<endIndex])
                } else {
                    reason = String(remainingText)
                }

                // Trim whitespace
                reason = reason?.trimmingCharacters(in: .whitespacesAndNewlines)
                if reason?.isEmpty == true {
                    reason = nil
                }
            }
        } else {
            // No sick day flag - backward compatible (default to false)
            shiftTypeIdString = metadataSection
            isSickDay = false
        }

        return (shiftTypeIdString, isSickDay, reason, userNotes)
    }

    /// Reify raw EventKit event to ScheduledShiftData (intermediate representation)
    /// This is the first step of the data transformation pipeline
    private func convertEventToShiftData(_ event: EKEvent) -> ScheduledShiftData? {
        // Extract shift type ID from event notes
        // Notes format: "SHIFT_TYPE_UUID|SICK_DAY:true\n---\nuser notes" or just "SHIFT_TYPE_UUID"
        guard let notes = event.notes else {
            return nil
        }

        let (shiftTypeIdString, isSickDay, reason, userNotes) = extractNotesAndShiftTypeId(from: notes, eventTitle: event.title)

        guard let shiftTypeId = UUID(uuidString: shiftTypeIdString) else {
            logger.error("Event '\(event.title)' has invalid shift type ID: '\(shiftTypeIdString)' (raw notes: '\(notes)')")
            return nil
        }

        // Extract start and end dates from event
        let startDate = Calendar.current.startOfDay(for: event.startDate)
        let endDate = Calendar.current.startOfDay(for: event.endDate)

        return ScheduledShiftData(
            eventIdentifier: event.eventIdentifier,
            shiftTypeId: shiftTypeId,
            startDate: startDate,
            endDate: endDate,
            title: event.title,
            location: event.location,
            notes: userNotes,
            isSickDay: isSickDay,
            reason: reason,
            eventTimes: event.isAllDay ? nil : (HourMinuteTime(from: event.startDate), HourMinuteTime(from: event.endDate))
        )
    }

    private func convertEventToShift(_ event: EKEvent, shiftTypes: [ShiftType]) -> ScheduledShift? {
        // Extract shift type ID from event notes
        // Notes format: "SHIFT_TYPE_UUID|SICK_DAY:true\n---\nuser notes" or just "SHIFT_TYPE_UUID"
        guard let notes = event.notes else {
            return nil
        }

        let (shiftTypeIdString, isSickDay, reason, userNotes) = extractNotesAndShiftTypeId(from: notes, eventTitle: event.title)

        guard let shiftTypeId = UUID(uuidString: shiftTypeIdString) else {
            logger.error("Event '\(event.title)' has invalid shift type ID: '\(shiftTypeIdString)' (raw notes: '\(notes)')")
            return nil
        }

        guard let shiftType = shiftTypes.first(where: { $0.id == shiftTypeId }) else {
            logger.warning("Shift type \(shiftTypeId) not found for event '\(event.title)'")
            return nil
        }

        // Extract start and end dates from event
        let startDate = Calendar.current.startOfDay(for: event.startDate)
        let endDate = Calendar.current.startOfDay(for: event.endDate)

        // A variable-time ("Project") shift type takes this event's own times
        let isCustomTimed = shiftType.hasVariableTimes && !event.isAllDay
        let effectiveType = isCustomTimed
            ? shiftType.withTimes(from: HourMinuteTime(from: event.startDate), to: HourMinuteTime(from: event.endDate))
            : shiftType

        let shift = ScheduledShift(
            id: UUID(uuidString: event.eventIdentifier) ?? UUID(),
            eventIdentifier: event.eventIdentifier,
            shiftType: effectiveType,
            date: startDate,
            endDate: endDate,
            notes: userNotes,
            isSickDay: isSickDay,
            reason: reason,
            hasCustomTimes: isCustomTimed
        )

        return shift
    }

    func markShiftAsSick(eventIdentifier: String, isSickDay: Bool, reason: String?) async throws {
        logger.debug("Marking shift \(eventIdentifier) as sick: \(isSickDay), reason: \(reason ?? "none")")

        // Check authorization
        guard try await isCalendarAuthorized() else {
            throw CalendarServiceError.notAuthorized
        }

        // Fetch the event by identifier
        guard let event = eventStore.event(withIdentifier: eventIdentifier) else {
            throw CalendarServiceError.eventConversionFailed("Event with identifier \(eventIdentifier) not found")
        }

        // Extract the shift type ID from current notes
        let currentNotes = event.notes ?? ""
        let (shiftTypeIdString, _, _, userNotes) = extractNotesAndShiftTypeId(from: currentNotes, eventTitle: event.title)

        // Build metadata with shift type ID and sick day flag
        var metadata = shiftTypeIdString
        if isSickDay {
            metadata += "|SICK_DAY:true"
        }

        // Update notes while preserving user notes and adding reason if provided
        var finalNotes = metadata

        // Add reason if provided
        if let reason = reason, !reason.isEmpty {
            finalNotes += "|REASON:\(reason)"
        }

        // Add existing user notes if they exist
        if let userNotes = userNotes, !userNotes.isEmpty {
            finalNotes += "\n---\n" + userNotes
        }

        event.notes = finalNotes

        // Save the updated event
        do {
            try eventStore.save(event, span: .thisEvent)
            logger.debug("Successfully marked shift \(eventIdentifier) as sick day: \(isSickDay)")
        } catch {
            logger.error("Failed to mark shift as sick: \(error.localizedDescription)")
            throw CalendarServiceError.eventConversionFailed("Failed to update sick day flag: \(error.localizedDescription)")
        }
    }
}

// MARK: - Error Types

enum CalendarServiceError: LocalizedError {
    case notAuthorized
    case dateCalculationFailed
    case eventConversionFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthorized:
            return "Calendar access not authorized"
        case .dateCalculationFailed:
            return "Failed to calculate dates"
        case .eventConversionFailed(let reason):
            return "Failed to convert event: \(reason)"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .notAuthorized:
            return "Please grant calendar access in Settings > Privacy > Calendars"
        case .dateCalculationFailed:
            return "Please check your device date and time settings"
        case .eventConversionFailed:
            return "Please try again or contact support if the problem persists"
        }
    }
}
