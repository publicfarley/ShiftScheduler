import Foundation

/// In-memory `CalendarServiceProtocol` used by Mock Data Mode.
///
/// Seeded from a `MockDataSet`; every read and write operates on that in-memory
/// state only, so the user can play with the canned data without touching
/// EventKit, files, UserDefaults or CloudKit. Always authorized.
///
/// The protocol requirements are `nonisolated` forwarders (the protocol is
/// MainActor-inferred in this module); they hop into the actor's isolated
/// implementation below.
actor MockDataCalendarService: CalendarServiceProtocol {
    private var shifts: [ScheduledShift]
    private var shiftTypes: [ShiftType]
    private var newEventCounter = 0

    private let calendar: Calendar
    private let now: @Sendable () -> Date

    nonisolated static let mockCalendarIdentifier = "mock-work-calendar"

    init(
        dataSet: MockDataSet,
        calendar: Calendar = .current,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.shifts = dataSet.scheduledShifts
        self.shiftTypes = dataSet.shiftTypes
        self.calendar = calendar
        self.now = now
    }

    // MARK: - CalendarServiceProtocol

    nonisolated func isCalendarAuthorized() async throws -> Bool { true }

    nonisolated func requestCalendarAccess() async throws -> Bool { true }

    nonisolated func loadShifts(from startDate: Date, to endDate: Date) async throws -> [ScheduledShift] {
        await shiftsInRange(from: startDate, to: endDate)
    }

    nonisolated func loadShiftsForNext30Days() async throws -> [ScheduledShift] {
        try await next30DaysShifts()
    }

    nonisolated func loadShiftsForCurrentMonth() async throws -> [ScheduledShift] {
        try await currentMonthShifts()
    }

    nonisolated func loadShiftsForExtendedRange() async throws -> [ScheduledShift] {
        try await extendedRangeShifts()
    }

    nonisolated func loadShift(eventIdentifier: String) async throws -> ScheduledShift? {
        await shift(withIdentifier: eventIdentifier)
    }

    nonisolated func loadShiftsAroundMonth(_ pivotMonth: Date, monthOffset: Int = 6) async throws -> (shifts: [ScheduledShift], rangeStart: Date, rangeEnd: Date) {
        try await shiftsAroundMonth(pivotMonth, monthOffset: monthOffset)
    }

    nonisolated func loadShiftData(from startDate: Date, to endDate: Date) async throws -> [ScheduledShiftData] {
        await shiftDataInRange(from: startDate, to: endDate)
    }

    nonisolated func loadShiftDataForToday() async throws -> [ScheduledShiftData] {
        await shiftDataForDayOffset(0)
    }

    nonisolated func loadShiftDataForTomorrow() async throws -> [ScheduledShiftData] {
        await shiftDataForDayOffset(1)
    }

    nonisolated func createShiftEvent(date: Date, shiftType: ShiftType, notes: String?) async throws -> ScheduledShift {
        try await insertShift(date: date, shiftType: shiftType, notes: notes)
    }

    nonisolated func updateShiftEvent(eventIdentifier: String, newShiftType: ShiftType, date: Date) async throws {
        try await replaceShiftType(eventIdentifier: eventIdentifier, newShiftType: newShiftType, date: date)
    }

    nonisolated func updateShiftTimes(eventIdentifier: String, from start: HourMinuteTime, to end: HourMinuteTime) async throws {
        try await retimeShift(eventIdentifier: eventIdentifier, from: start, to: end)
    }

    nonisolated func moveShift(eventIdentifier: String, to date: Date) async throws {
        try await relocateShift(eventIdentifier: eventIdentifier, to: date)
    }

    nonisolated func deleteShiftEvent(eventIdentifier: String) async throws {
        try await removeShift(eventIdentifier: eventIdentifier)
    }

    nonisolated func deleteMultipleShiftEvents(_ eventIdentifiers: [String]) async throws -> Int {
        await removeShifts(eventIdentifiers: eventIdentifiers)
    }

    nonisolated func updateEventsWithShiftType(_ shiftType: ShiftType) async throws -> Int {
        try await cascadeShiftType(shiftType)
    }

    nonisolated func updateShiftNotes(eventIdentifier: String, notes: String) async throws {
        try await setNotes(eventIdentifier: eventIdentifier, notes: notes)
    }

    nonisolated func resyncAllCalendarEvents() async throws -> (updated: Int, total: Int) {
        try await resyncAll()
    }

    nonisolated func markShiftAsSick(eventIdentifier: String, isSickDay: Bool, reason: String?) async throws {
        try await setSick(eventIdentifier: eventIdentifier, isSickDay: isSickDay, reason: reason)
    }

    nonisolated func recoverShiftTypeData() async throws -> CalendarShiftTypeRecovery.Result {
        CalendarShiftTypeRecovery.Result(shiftTypes: [], locations: [])
    }

    nonisolated func availableCalendars() async throws -> [CalendarAudit.AuditCalendar] {
        [CalendarAudit.AuditCalendar(id: Self.mockCalendarIdentifier, title: "Mock Work Calendar", sourceTitle: "Mock Data")]
    }

    nonisolated func loadCalendarEvents(calendarIdentifier: String, from startDate: Date, through endDate: Date) async throws -> [CalendarAudit.ExternalEvent] {
        try await externalEvents(calendarIdentifier: calendarIdentifier, from: startDate, through: endDate)
    }

    // MARK: - Isolated implementation (reads)

    private func shift(withIdentifier eventIdentifier: String) -> ScheduledShift? {
        shifts.first { $0.eventIdentifier == eventIdentifier }
    }

    private func shiftsInRange(from startDate: Date, to endDate: Date) -> [ScheduledShift] {
        shifts
            .filter { intersects($0, from: startDate, to: endDate) }
            .sorted { $0.date < $1.date }
    }

    private func next30DaysShifts() throws -> [ScheduledShift] {
        let start = calendar.startOfDay(for: now())
        let end = calendar.date(byAdding: .day, value: 30, to: start) ?? start
        return shiftsInRange(from: start, to: end)
    }

    private func currentMonthShifts() throws -> [ScheduledShift] {
        guard let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now())),
              let end = calendar.date(byAdding: DateComponents(month: 1), to: start) else {
            throw CalendarServiceError.dateCalculationFailed
        }
        return shiftsInRange(from: start, to: end)
    }

    private func extendedRangeShifts() throws -> [ScheduledShift] {
        let (start, end) = try extendedRange()
        return shiftsInRange(from: start, to: end)
    }

    private func extendedRange() throws -> (Date, Date) {
        let today = now()
        guard let start = calendar.date(byAdding: DateComponents(month: -6), to: today),
              let end = calendar.date(byAdding: DateComponents(month: 6), to: today) else {
            throw CalendarServiceError.dateCalculationFailed
        }
        return (start, end)
    }

    private func shiftsAroundMonth(_ pivotMonth: Date, monthOffset: Int) throws -> (shifts: [ScheduledShift], rangeStart: Date, rangeEnd: Date) {
        let pivotStart = calendar.date(from: calendar.dateComponents([.year, .month], from: pivotMonth)) ?? pivotMonth
        guard let start = calendar.date(byAdding: .month, value: -monthOffset, to: pivotStart),
              let end = calendar.date(byAdding: .month, value: monthOffset + 1, to: pivotStart) else {
            throw CalendarServiceError.dateCalculationFailed
        }
        return (shifts: shiftsInRange(from: start, to: end), rangeStart: start, rangeEnd: end)
    }

    private func shiftDataInRange(from startDate: Date, to endDate: Date) async -> [ScheduledShiftData] {
        var result: [ScheduledShiftData] = []
        for shift in shiftsInRange(from: startDate, to: endDate) {
            if let data = await shiftData(for: shift) { result.append(data) }
        }
        return result.sorted { $0.startDate < $1.startDate }
    }

    private func shiftDataForDayOffset(_ offset: Int) async -> [ScheduledShiftData] {
        let today = calendar.startOfDay(for: now())
        let start = calendar.date(byAdding: .day, value: offset, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return await shiftDataInRange(from: start, to: end)
    }

    private func externalEvents(calendarIdentifier: String, from startDate: Date, through endDate: Date) throws -> [CalendarAudit.ExternalEvent] {
        guard calendarIdentifier == Self.mockCalendarIdentifier else {
            throw CalendarServiceError.eventConversionFailed("Calendar not found")
        }
        let rangeStart = calendar.startOfDay(for: startDate)
        let lastDay = calendar.startOfDay(for: endDate)
        guard let rangeEnd = calendar.date(byAdding: .day, value: 1, to: lastDay) else {
            throw CalendarServiceError.dateCalculationFailed
        }
        return shifts
            .filter { $0.date >= rangeStart && $0.date < rangeEnd }
            .sorted { $0.date < $1.date }
            .map { shift in
                let title = shift.shiftType.map { "\($0.symbol): \($0.title)" }
                return CalendarAudit.ExternalEvent(date: calendar.startOfDay(for: shift.date), title: title)
            }
    }

    // MARK: - Isolated implementation (writes)

    private func insertShift(date: Date, shiftType: ShiftType, notes: String?) async throws -> ScheduledShift {
        try requireTimes(shiftType)
        let startDate = calendar.startOfDay(for: date)
        let candidate = await makeShift(
            id: UUID(),
            eventIdentifier: "",
            shiftType: shiftType,
            startDay: startDate,
            notes: normalized(notes),
            isSickDay: false,
            reason: nil
        )

        if let overlapping = await firstOverlap(of: candidate, in: shifts) {
            let titles = [overlapping.shiftType?.title].compactMap { $0 }
            throw ScheduleError.overlappingShifts(date: startDate, existingShifts: titles)
        }

        newEventCounter += 1
        let shift = await makeShift(
            id: UUID(),
            eventIdentifier: "mock-event-new-\(newEventCounter)",
            shiftType: shiftType,
            startDay: startDate,
            notes: candidate.notes,
            isSickDay: false,
            reason: nil
        )
        shifts.append(shift)
        upsertShiftType(shiftType)
        return shift
    }

    private func replaceShiftType(eventIdentifier: String, newShiftType: ShiftType, date: Date) async throws {
        guard let index = shifts.firstIndex(where: { $0.eventIdentifier == eventIdentifier }) else {
            throw CalendarServiceError.eventConversionFailed("Event with identifier \(eventIdentifier) not found")
        }
        try requireTimes(newShiftType)

        let startDate = calendar.startOfDay(for: date)
        let existing = shifts[index]
        // Like the real service, notes belong to the old shift type and are cleared.
        let updated = await makeShift(
            id: existing.id,
            eventIdentifier: eventIdentifier,
            shiftType: newShiftType,
            startDay: startDate,
            notes: nil,
            isSickDay: existing.isSickDay,
            reason: existing.reason
        )

        let others = shifts.enumerated().filter { $0.offset != index }.map { $0.element }
        if let overlapping = await firstOverlap(of: updated, in: others) {
            let titles = [overlapping.shiftType?.title].compactMap { $0 }
            throw ScheduleError.overlappingShifts(date: startDate, existingShifts: titles)
        }

        shifts[index] = updated
        upsertShiftType(newShiftType)
    }

    private func retimeShift(eventIdentifier: String, from start: HourMinuteTime, to end: HourMinuteTime) async throws {
        let index = try indexOfShift(eventIdentifier)
        let existing = shifts[index]
        guard let type = existing.shiftType, isVariableTimeType(type.id) else {
            throw ScheduleError.invalidShiftData("Only a shift whose type has times set per shift can have its times changed")
        }
        let retimedType = type.withTimes(from: start, to: end)
        try requireTimes(retimedType)

        let startDate = calendar.startOfDay(for: existing.date)
        let updated = await makeShift(
            id: existing.id,
            eventIdentifier: eventIdentifier,
            shiftType: retimedType,
            startDay: startDate,
            notes: existing.notes,
            isSickDay: existing.isSickDay,
            reason: existing.reason
        )

        let others = shifts.enumerated().filter { $0.offset != index }.map { $0.element }
        if let overlapping = await firstOverlap(of: updated, in: others) {
            let titles = [overlapping.shiftType?.title].compactMap { $0 }
            throw ScheduleError.overlappingShifts(date: startDate, existingShifts: titles)
        }
        shifts[index] = updated
    }

    private func relocateShift(eventIdentifier: String, to date: Date) async throws {
        let index = try indexOfShift(eventIdentifier)
        switch await ShiftMove.plan(shifts[index], to: date, among: shifts, calendar: calendar) {
        case .success(let moved):
            shifts[index] = moved
        case .failure(.overlapping(let day, let titles)):
            throw ScheduleError.overlappingShifts(date: day, existingShifts: titles)
        }
    }

    private func removeShift(eventIdentifier: String) throws {
        guard let index = shifts.firstIndex(where: { $0.eventIdentifier == eventIdentifier }) else {
            throw ScheduleError.calendarEventDeletionFailed("Event with identifier \(eventIdentifier) not found")
        }
        shifts.remove(at: index)
    }

    private func removeShifts(eventIdentifiers: [String]) -> Int {
        var deleted = 0
        for identifier in eventIdentifiers {
            if let index = shifts.firstIndex(where: { $0.eventIdentifier == identifier }) {
                shifts.remove(at: index)
                deleted += 1
            }
        }
        return deleted
    }

    private func cascadeShiftType(_ shiftType: ShiftType) async throws -> Int {
        upsertShiftType(shiftType)

        // All mock shifts are in memory, so every matching shift is updated
        // (the real service is limited to the range it can query efficiently).
        var updatedCount = 0
        for index in shifts.indices {
            let shift = shifts[index]
            guard shift.shiftType?.id == shiftType.id else { continue }
            // A variable-time type keeps each shift's own times
            var cascaded = shiftType
            if shiftType.hasVariableTimes, let times = shift.shiftType?.duration.times {
                cascaded = shiftType.withTimes(from: times.from, to: times.to)
            }
            shifts[index] = await makeShift(
                id: shift.id,
                eventIdentifier: shift.eventIdentifier,
                shiftType: cascaded,
                startDay: calendar.startOfDay(for: shift.date),
                notes: shift.notes,
                isSickDay: shift.isSickDay,
                reason: shift.reason
            )
            updatedCount += 1
        }
        return updatedCount
    }

    private func resyncAll() async throws -> (updated: Int, total: Int) {
        let types = shiftTypes
        guard !types.isEmpty else { return (updated: 0, total: 0) }
        var total = 0
        for type in types {
            total += try await cascadeShiftType(type)
        }
        return (updated: total, total: total)
    }

    private func setNotes(eventIdentifier: String, notes: String) async throws {
        let index = try indexOfShift(eventIdentifier)
        let shift = shifts[index]
        shifts[index] = await ScheduledShift(
            id: shift.id,
            eventIdentifier: shift.eventIdentifier,
            shiftType: shift.shiftType,
            date: shift.date,
            endDate: shift.endDate,
            notes: normalized(notes),
            isSickDay: shift.isSickDay,
            reason: shift.reason,
            hasCustomTimes: shift.hasCustomTimes
        )
    }

    private func setSick(eventIdentifier: String, isSickDay: Bool, reason: String?) async throws {
        let index = try indexOfShift(eventIdentifier)
        let shift = shifts[index]
        shifts[index] = await ScheduledShift(
            id: shift.id,
            eventIdentifier: shift.eventIdentifier,
            shiftType: shift.shiftType,
            date: shift.date,
            endDate: shift.endDate,
            notes: shift.notes,
            isSickDay: isSickDay,
            reason: isSickDay ? normalized(reason) : nil,
            hasCustomTimes: shift.hasCustomTimes
        )
    }

    // MARK: - Helpers

    private func indexOfShift(_ eventIdentifier: String) throws -> Int {
        guard let index = shifts.firstIndex(where: { $0.eventIdentifier == eventIdentifier }) else {
            throw CalendarServiceError.eventConversionFailed("Event with identifier \(eventIdentifier) not found")
        }
        return index
    }

    /// A variable-time ("Project") shift type must be given its times before it is scheduled.
    private func requireTimes(_ shiftType: ShiftType) throws {
        if shiftType.hasVariableTimes {
            throw ScheduleError.invalidShiftData("Choose a start and end time for \(shiftType.title)")
        }
        if let times = shiftType.duration.times, times.from.hour == times.to.hour, times.from.minute == times.to.minute {
            throw ScheduleError.invalidShiftData("The start and end time cannot be the same")
        }
    }

    private func isVariableTimeType(_ id: UUID) -> Bool {
        shiftTypes.first(where: { $0.id == id })?.hasVariableTimes == true
    }

    private func upsertShiftType(_ shiftType: ShiftType) {
        if let index = shiftTypes.firstIndex(where: { $0.id == shiftType.id }) {
            // A scheduled Project shift carries its own times: keep the template variable
            if shiftTypes[index].hasVariableTimes { return }
            shiftTypes[index] = shiftType
        } else {
            shiftTypes.append(shiftType)
        }
    }

    private func normalized(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }

    private func makeShift(
        id: UUID,
        eventIdentifier: String,
        shiftType: ShiftType,
        startDay: Date,
        notes: String?,
        isSickDay: Bool,
        reason: String?
    ) async -> ScheduledShift {
        let spansNextDay = await shiftType.duration.spansNextDay
        let endDay = spansNextDay
            ? (calendar.date(byAdding: .day, value: 1, to: startDay) ?? startDay)
            : startDay
        return await ScheduledShift(
            id: id,
            eventIdentifier: eventIdentifier,
            shiftType: shiftType,
            date: startDay,
            endDate: endDay,
            notes: notes,
            isSickDay: isSickDay,
            reason: reason,
            hasCustomTimes: isVariableTimeType(shiftType.id) && shiftType.duration.times != nil
        )
    }

    private func shiftData(for shift: ScheduledShift) async -> ScheduledShiftData? {
        guard let type = shift.shiftType else { return nil }
        let address = type.location.address
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return await ScheduledShiftData(
            eventIdentifier: shift.eventIdentifier,
            shiftTypeId: type.id,
            startDate: calendar.startOfDay(for: shift.date),
            endDate: calendar.startOfDay(for: shift.endDate),
            title: "\(type.symbol): \(type.title)",
            location: "\(type.location.name): \(address)",
            notes: shift.notes,
            isSickDay: shift.isSickDay,
            reason: shift.reason,
            eventTimes: type.duration.times
        )
    }

    /// The half-open time interval a shift occupies, computed with the injected calendar.
    private func interval(of shift: ScheduledShift) -> (start: Date, end: Date) {
        let startDay = calendar.startOfDay(for: shift.date)
        let endDay = calendar.startOfDay(for: shift.endDate)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: endDay) ?? endDay

        guard let duration = shift.shiftType?.duration else {
            return (startDay, nextDay)
        }
        switch duration {
        case .allDay, .variable:
            return (startDay, nextDay)
        case .scheduled(let from, let to):
            let start = calendar.date(bySettingHour: from.hour, minute: from.minute, second: 0, of: startDay) ?? startDay
            let end = calendar.date(bySettingHour: to.hour, minute: to.minute, second: 0, of: endDay) ?? nextDay
            return (start, end)
        }
    }

    private func intersects(_ shift: ScheduledShift, from startDate: Date, to endDate: Date) -> Bool {
        let range = interval(of: shift)
        return range.start < endDate && range.end > startDate
    }

    /// Mirrors `ScheduledShift.overlaps(with:)`: all-day shifts conflict with anything
    /// starting the same day; otherwise intervals must intersect.
    private func firstOverlap(of candidate: ScheduledShift, in others: [ScheduledShift]) async -> ScheduledShift? {
        let candidateAllDay = await candidate.shiftType?.duration.isAllDay == true
        for other in others {
            let otherAllDay = await other.shiftType?.duration.isAllDay == true
            if candidateAllDay || otherAllDay {
                if calendar.isDate(candidate.date, inSameDayAs: other.date) { return other }
                continue
            }
            let a = interval(of: candidate)
            let b = interval(of: other)
            if a.start < b.end && a.end > b.start { return other }
        }
        return nil
    }
}
