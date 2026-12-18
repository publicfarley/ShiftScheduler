import Foundation

/// Thin orchestration layer over the app's services for CLI operations.
/// Not Redux: commands are one-shot, so state lives in persistence and the calendar.
final class CLIController {
    let persistence: PersistenceServiceProtocol
    let calendar: CalendarServiceProtocol
    let currentDay: CurrentDayServiceProtocol
    /// Clock for change log timestamps.
    let now: @Sendable () -> Date

    /// Waits for the CloudKit writes the repositories have started; see `finishCloudWrites()`.
    private let waitForCloudWrites: @Sendable () async -> [CloudWriteFailure]

    convenience init(dataDirectory: URL? = nil) {
        let cloudKit = CloudKitManager()
        let shiftTypeRepository = ShiftTypeRepository(directoryURL: dataDirectory, cloudStore: cloudKit)
        self.init(
            shiftTypeRepository: shiftTypeRepository,
            locationRepository: LocationRepository(directoryURL: dataDirectory, cloudStore: cloudKit),
            dataDirectory: dataDirectory,
            calendar: CalendarService(shiftTypeRepository: shiftTypeRepository)
        )
    }

    /// Builds the controller over real repositories, keeping them so that
    /// `finishCloudWrites()` can wait for the CloudKit writes they start.
    convenience init(
        shiftTypeRepository: ShiftTypeRepository,
        locationRepository: LocationRepository,
        dataDirectory: URL?,
        calendar: CalendarServiceProtocol,
        currentDay: CurrentDayServiceProtocol = CurrentDayService()
    ) {
        self.init(
            persistence: PersistenceService(
                shiftTypeRepository: shiftTypeRepository,
                locationRepository: locationRepository,
                changeLogRepository: ChangeLogRepository(directoryURL: dataDirectory),
                userProfileRepository: UserProfileRepository(directoryURL: dataDirectory)
            ),
            calendar: calendar,
            currentDay: currentDay,
            waitForCloudWrites: {
                async let shiftTypeFailures = shiftTypeRepository.finishCloudWrites()
                async let locationFailures = locationRepository.finishCloudWrites()
                return await shiftTypeFailures + locationFailures
            }
        )
    }

    init(
        persistence: PersistenceServiceProtocol,
        calendar: CalendarServiceProtocol,
        currentDay: CurrentDayServiceProtocol,
        now: @escaping @Sendable () -> Date = { Date() },
        waitForCloudWrites: @escaping @Sendable () async -> [CloudWriteFailure] = { [] }
    ) {
        self.persistence = persistence
        self.calendar = calendar
        self.currentDay = currentDay
        self.now = now
        self.waitForCloudWrites = waitForCloudWrites
    }

    // MARK: - Authorization

    func requireCalendarAuthorization() async throws {
        guard try await calendar.isCalendarAuthorized() else {
            throw CLIError.calendarNotAuthorized
        }
    }

    // MARK: - Shift type resolution
    //
    // The CLI keeps its own data directory, so it can lack the shift types that
    // calendar events point at. Such events cannot show as shifts. Before a read
    // command lists shifts, rebuild the missing types from the events themselves.

    /// Outcome of loading shifts for a range.
    struct ShiftLoad {
        var shifts: [ScheduledShift]
        /// Shift types rebuilt from calendar events (local file only).
        var rebuiltTypes: Int
        /// Events still hidden because their shift type is unknown.
        var skippedEvents: Int
    }

    func loadShiftsResolvingTypes(from start: Date, to end: Date) async throws -> ShiftLoad {
        let events = try await calendar.loadShiftData(from: start, to: end)
        var known = Set(try await persistence.loadShiftTypes().map(\.id))
        var rebuilt = 0

        let unresolved = ShiftTypeResolution.unresolvedShiftTypeIds(in: events, knownIds: known)
        if !unresolved.isEmpty {
            let recovery = try await calendar.recoverShiftTypeData()
            let wanted = recovery.shiftTypes.filter { unresolved.contains($0.id) }
            rebuilt = try await persistence.restoreMissing(shiftTypes: wanted, locations: recovery.locations).shiftTypes
            known = Set(try await persistence.loadShiftTypes().map(\.id))
        }

        let shifts = try await calendar.loadShifts(from: start, to: end)
        return ShiftLoad(
            shifts: shifts,
            rebuiltTypes: rebuilt,
            skippedEvents: ShiftTypeResolution.skippedEventCount(in: events, knownIds: known)
        )
    }

    /// Writes notices about a shift load to stderr, so stdout stays clean for scripts.
    func reportNotices(for load: ShiftLoad) {
        for line in OutputFormatter.resolutionNotices(rebuiltTypes: load.rebuiltTypes, skippedEvents: load.skippedEvents) {
            FileHandle.standardError.write(Data((line + "\n").utf8))
        }
    }

    // MARK: - CloudKit

    /// Waits for the CloudKit saves and deletes of shift types and locations, which
    /// the repositories start in the background, and returns those that failed.
    /// A command must call this before exiting, or the process ends first and the
    /// change never reaches iCloud.
    func finishCloudWrites() async -> [CloudWriteFailure] {
        await waitForCloudWrites()
    }

    /// Waits for CloudKit writes and warns on stderr about any that failed. The
    /// local save stands, so the command still succeeds and stdout is unchanged.
    func finishCloudWritesReportingFailures() async {
        for failure in await finishCloudWrites() {
            FileHandle.standardError.write(Data(OutputFormatter.cloudWriteFailureNotice(failure).utf8))
        }
    }

    /// Pulls shift types and locations from CloudKit and waits for the result.
    func syncFromCloudKit() async throws -> (shiftTypes: Int, locations: Int) {
        guard CloudKitManager.isSyncAvailable else { throw CLIError.cloudKitUnavailable }
        return try await persistence.pullFromCloudKit()
    }

    // MARK: - Reference resolution
    //
    // Commands accept UUIDs (unambiguous, agent-friendly) or human-readable
    // names/titles/symbols (unique match required).

    func resolveShiftType(_ reference: String) async throws -> ShiftType {
        let types = try await persistence.loadShiftTypes()
        switch ReferenceResolver.shiftType(reference, in: types) {
        case .success(let type):
            return type
        case .failure(.notFound):
            throw CLIError.shiftTypeNotFound(reference)
        case .failure(.ambiguous(_, let candidates)):
            throw CLIError.ambiguous(kind: "shift type", reference: reference, candidates: Self.describe(candidates))
        }
    }

    func resolveLocation(_ reference: String) async throws -> Location {
        let locations = try await persistence.loadLocations()
        switch ReferenceResolver.location(reference, in: locations) {
        case .success(let location):
            return location
        case .failure(.notFound):
            throw CLIError.locationNotFound(reference)
        case .failure(.ambiguous(_, let candidates)):
            throw CLIError.ambiguous(kind: "location", reference: reference, candidates: Self.describe(candidates))
        }
    }

    private static func describe(_ candidates: [ReferenceResolver.Candidate]) -> [String] {
        candidates.map { "\($0.id.uuidString)  \($0.name)" }
    }

    /// Finds a shift by its event identifier, whatever its date.
    func findShift(eventIdentifier: String) async throws -> ScheduledShift {
        try await requireCalendarAuthorization()
        guard let match = try await calendar.loadShift(eventIdentifier: eventIdentifier) else {
            throw CLIError.shiftNotFound(eventIdentifier)
        }
        return match
    }

    // MARK: - Schedule operations (with audit trail + undo stack)
    //
    // Each operation is split in two. `plan…` does every read and check the
    // real command needs and returns what it found; it writes nothing, so
    // --dry-run calls only that. The second half takes the plan and writes.

    struct AddShiftPlan: Sendable {
        let date: Date
        let shiftType: ShiftType
        let notes: String?
    }

    struct ShiftChangePlan: Sendable {
        /// The shift as it is now.
        let shift: ScheduledShift
        let reason: String?
    }

    struct SwitchShiftPlan: Sendable {
        let shift: ScheduledShift
        let newType: ShiftType
        let reason: String?
    }

    struct EditNotesPlan: Sendable {
        let shift: ScheduledShift
        let notes: String
    }

    struct EditTimesPlan: Sendable {
        /// The shift as it is now.
        let shift: ScheduledShift
        let start: HourMinuteTime
        let end: HourMinuteTime

        /// The shift's type with the new times.
        var retimedType: ShiftType? {
            shift.shiftType?.withTimes(from: start, to: end)
        }
    }

    func planAddShift(
        date: Date,
        typeReference: String,
        notes: String?,
        start: HourMinuteTime? = nil,
        end: HourMinuteTime? = nil
    ) async throws -> AddShiftPlan {
        try await requireCalendarAuthorization()
        let type = try Self.applyTimes(start: start, end: end, to: try await resolveShiftType(typeReference))
        return AddShiftPlan(date: date, shiftType: type, notes: notes)
    }

    /// A Project-style type (times set per shift) needs --start and --end;
    /// any other type takes its times from the type and refuses them.
    static func applyTimes(start: HourMinuteTime?, end: HourMinuteTime?, to type: ShiftType) throws -> ShiftType {
        guard type.hasVariableTimes else {
            if start != nil || end != nil {
                throw CLIError.invalidOperation("'\(type.title)' has fixed times; --start and --end are only for shift types with times set per shift")
            }
            return type
        }
        guard let start, let end else {
            throw CLIError.invalidOperation("'\(type.title)' has times set per shift: pass both --start and --end")
        }
        guard start != end else {
            throw CLIError.invalidOperation("--start and --end cannot be the same time")
        }
        return type.withTimes(from: start, to: end)
    }

    func addShift(_ plan: AddShiftPlan) async throws -> ScheduledShift {
        let shift = try await calendar.createShiftEvent(date: plan.date, shiftType: plan.shiftType, notes: plan.notes)
        let entry = try await makeEntry(type: .created, date: plan.date, old: nil, new: snapshot(plan.shiftType), reason: plan.notes)
        try await record(entry)
        return shift
    }

    func planDeleteShift(eventIdentifier: String, reason: String?) async throws -> ShiftChangePlan {
        ShiftChangePlan(shift: try await findShift(eventIdentifier: eventIdentifier), reason: reason)
    }

    func deleteShift(_ plan: ShiftChangePlan) async throws -> ScheduledShift {
        try await calendar.deleteShiftEvent(eventIdentifier: plan.shift.eventIdentifier)
        let entry = try await makeEntry(
            type: .deleted,
            date: plan.shift.date,
            old: plan.shift.shiftType.map(snapshot),
            new: nil,
            reason: plan.reason
        )
        try await record(entry)
        return plan.shift
    }

    func planSwitchShift(
        eventIdentifier: String,
        toTypeReference: String,
        reason: String?,
        start: HourMinuteTime? = nil,
        end: HourMinuteTime? = nil
    ) async throws -> SwitchShiftPlan {
        let shift = try await findShift(eventIdentifier: eventIdentifier)
        let newType = try Self.applyTimes(start: start, end: end, to: try await resolveShiftType(toTypeReference))
        if shift.shiftType?.id == newType.id {
            throw CLIError.invalidOperation("Shift is already of type '\(newType.title)'")
        }
        return SwitchShiftPlan(shift: shift, newType: newType, reason: reason)
    }

    func switchShift(_ plan: SwitchShiftPlan) async throws {
        try await calendar.updateShiftEvent(eventIdentifier: plan.shift.eventIdentifier, newShiftType: plan.newType, date: plan.shift.date)
        let entry = try await makeEntry(
            type: .switched,
            date: plan.shift.date,
            old: plan.shift.shiftType.map(snapshot),
            new: snapshot(plan.newType),
            reason: plan.reason
        )
        try await record(entry)
    }

    func planUpdateShiftNotes(eventIdentifier: String, notes: String) async throws -> EditNotesPlan {
        EditNotesPlan(shift: try await findShift(eventIdentifier: eventIdentifier), notes: notes)
    }

    func updateShiftNotes(_ plan: EditNotesPlan) async throws {
        try await calendar.updateShiftNotes(eventIdentifier: plan.shift.eventIdentifier, notes: plan.notes)
    }

    func planUpdateShiftTimes(eventIdentifier: String, start: HourMinuteTime, end: HourMinuteTime) async throws -> EditTimesPlan {
        let shift = try await findShift(eventIdentifier: eventIdentifier)
        guard shift.canEditTimes else {
            let title = shift.shiftType?.title ?? "This shift"
            throw CLIError.invalidOperation("'\(title)' has fixed times; only shifts whose type has times set per shift can change them")
        }
        guard start != end else {
            throw CLIError.invalidOperation("--start and --end cannot be the same time")
        }
        return EditTimesPlan(shift: shift, start: start, end: end)
    }

    /// Changes a Project shift's times and records it in the change log and undo stack.
    func updateShiftTimes(_ plan: EditTimesPlan) async throws {
        try await calendar.updateShiftTimes(eventIdentifier: plan.shift.eventIdentifier, from: plan.start, to: plan.end)
        let entry = try await makeEntry(
            type: .timesChanged,
            date: plan.shift.date,
            old: plan.shift.shiftType.map(snapshot),
            new: plan.retimedType.map(snapshot),
            reason: plan.shift.notes
        )
        try await record(entry)
    }

    // MARK: - Undo / Redo
    //
    // Implemented against change-log snapshots. The affected calendar event is
    // located by date + shift type (event identifiers are not stored in
    // ChangeLogEntry).

    func planUndo() async throws -> HistoryStepPlan {
        let (undoStack, _) = try await persistence.loadUndoRedoStacks()
        guard let entry = undoStack.last else { throw CLIError.nothingToUndo }
        try await requireCalendarAuthorization()
        return HistoryStepPlan(direction: .undo, entry: entry, mutation: try await historyMutation(for: entry, direction: .undo))
    }

    func planRedo() async throws -> HistoryStepPlan {
        let (_, redoStack) = try await persistence.loadUndoRedoStacks()
        guard let entry = redoStack.last else { throw CLIError.nothingToRedo }
        try await requireCalendarAuthorization()
        return HistoryStepPlan(direction: .redo, entry: entry, mutation: try await historyMutation(for: entry, direction: .redo))
    }

    /// Makes the calendar change and moves the entry to the other stack.
    func perform(_ plan: HistoryStepPlan) async throws -> ChangeLogEntry {
        var (undoStack, redoStack) = try await persistence.loadUndoRedoStacks()
        let source = plan.direction == .undo ? undoStack : redoStack
        guard source.last?.id == plan.entry.id else {
            throw CLIError.invalidOperation("The undo history changed while the command ran; nothing was changed")
        }
        try await calendar.apply(plan.mutation)
        switch plan.direction {
        case .undo:
            undoStack.removeLast()
            redoStack.append(plan.entry)
        case .redo:
            redoStack.removeLast()
            undoStack.append(plan.entry)
        }
        try await persistence.saveUndoRedoStacks(undo: undoStack, redo: redoStack)
        return plan.entry
    }

    /// The calendar change that undoes or redoes a change log entry.
    private func historyMutation(for entry: ChangeLogEntry, direction: HistoryStepPlan.Direction) async throws -> CalendarMutation {
        let types = try await persistence.loadShiftTypes()
        let plan = try await calendar.historyMutation(
            for: entry,
            direction: direction == .undo ? .undo : .redo,
            shiftTypes: types
        )
        switch plan {
        case .success(let mutation):
            return mutation
        case .failure(let error):
            throw CLIError.cannotRevert(error.message)
        }
    }

    // MARK: - Locations

    /// Resolves the location and checks that no shift type uses it.
    func planDeleteLocation(_ reference: String) async throws -> Location {
        let location = try await resolveLocation(reference)
        let types = try await persistence.loadShiftTypes()
        let dependents = types.filter { $0.location.id == location.id }
        guard dependents.isEmpty else {
            throw CLIError.locationInUse(name: location.name, usedBy: dependents.map(\.title))
        }
        return location
    }

    func deleteLocation(_ location: Location) async throws {
        try await persistence.deleteLocation(id: location.id)
    }

    func planEditLocation(_ reference: String, name: String?, address: String?) async throws -> EditLocationPlan {
        let before = try await resolveLocation(reference)
        var after = before
        if let name { after.name = name }
        if let address { after.address = address }
        let dependents = try await persistence.loadShiftTypes().filter { $0.location.id == before.id }
        let affectedEvents = dependents.isEmpty ? 0 : await eventCount(usingTypes: Set(dependents.map(\.id)))
        return EditLocationPlan(before: before, after: after, dependentTypes: dependents, affectedEvents: affectedEvents)
    }

    /// Saves an edited location and cascades the change to shift types and,
    /// when the calendar is available, existing calendar events.
    func editLocation(_ plan: EditLocationPlan) async throws -> (cascadedTypes: Int, cascadedEvents: Int) {
        try await persistence.saveLocation(plan.after)
        let updatedTypes = try await persistence.updateShiftTypesWithLocation(plan.after)
        let cascadedEvents = await cascadeToCalendar(updatedTypes)
        return (updatedTypes.count, cascadedEvents)
    }

    // MARK: - Change log

    /// Number of change log entries a purge with this cutoff would delete.
    func planPurge(olderThan cutoff: Date) async throws -> Int {
        ChangeLogPurge.count(in: try await persistence.loadChangeLogEntries(), olderThan: cutoff)
    }

    // MARK: - Counting calendar events

    /// Calendar events in the cascade range that use any of these shift types,
    /// or nil when the calendar is not authorized (the cascade is then skipped).
    func eventCount(usingTypes typeIds: Set<UUID>) async -> Int? {
        guard (try? await calendar.isCalendarAuthorized()) == true,
              let shifts = try? await calendar.loadShiftsForExtendedRange() else { return nil }
        return ShiftCascade.affectedEventCount(in: shifts, typeIds: typeIds)
    }

    /// How far back and ahead of today "every shift" reaches.
    private static let historyYearsBack = 10
    private static let historyYearsAhead = 5

    /// Calendar events anywhere in the calendar's history that use any of these
    /// shift types, or nil when the calendar is not authorized or cannot be read.
    func eventCountInHistory(usingTypes typeIds: Set<UUID>) async -> Int? {
        guard (try? await calendar.isCalendarAuthorized()) == true else { return nil }
        let today = now()
        // Keyed by event: a shift that overlaps two adjacent searches is returned by both
        var shiftsByEvent: [String: ScheduledShift] = [:]
        // One year per query: EventKit caps a single date-range query at four years
        for offset in -Self.historyYearsBack..<Self.historyYearsAhead {
            guard let start = Self.gregorian.date(byAdding: .year, value: offset, to: today),
                  let end = Self.gregorian.date(byAdding: .year, value: offset + 1, to: today),
                  let shifts = try? await calendar.loadShifts(from: start, to: end) else { return nil }
            for shift in shifts {
                shiftsByEvent[shift.eventIdentifier] = shift
            }
        }
        return ShiftCascade.affectedEventCount(in: Array(shiftsByEvent.values), typeIds: typeIds)
    }

    private static let gregorian = Calendar(identifier: .gregorian)

    struct DeleteShiftTypePlan: Sendable {
        let type: ShiftType
        /// Calendar events that use the type, across the whole history;
        /// nil when the calendar is not available.
        let referencingEvents: Int?
    }

    func planDeleteShiftType(_ reference: String) async throws -> DeleteShiftTypePlan {
        let type = try await resolveShiftType(reference)
        return DeleteShiftTypePlan(type: type, referencingEvents: await eventCountInHistory(usingTypes: [type.id]))
    }

    // MARK: - Shift types

    /// Saves an edited shift type and cascades the change to existing calendar
    /// events when the calendar is available.
    func saveShiftTypeCascading(_ type: ShiftType) async throws -> Int {
        try await persistence.saveShiftType(type)
        return await cascadeToCalendar([type])
    }

    /// Best-effort calendar cascade: skipped silently when the calendar is not
    /// authorized (persistence remains the source of truth for the edit itself).
    private func cascadeToCalendar(_ types: [ShiftType]) async -> Int {
        guard (try? await calendar.isCalendarAuthorized()) == true else { return 0 }
        var count = 0
        for type in types {
            count += (try? await calendar.updateEventsWithShiftType(type)) ?? 0
        }
        return count
    }

    // MARK: - Private helpers

    private func snapshot(_ type: ShiftType) -> ShiftSnapshot {
        ShiftSnapshot(
            shiftTypeId: type.id,
            symbol: type.symbol,
            title: type.title,
            shiftDescription: type.shiftDescription,
            duration: type.duration,
            locationName: type.location.name,
            locationAddress: type.location.address
        )
    }

    private func makeEntry(
        type: ChangeType,
        date: Date,
        old: ShiftSnapshot?,
        new: ShiftSnapshot?,
        reason: String?
    ) async throws -> ChangeLogEntry {
        let profile = try await persistence.loadUserProfile()
        let name = profile.displayName.isEmpty ? "CLI" : profile.displayName
        return ChangeLogEntry(
            timestamp: now(),
            userId: profile.userId,
            userDisplayName: name,
            changeType: type,
            scheduledShiftDate: date,
            oldShiftSnapshot: old,
            newShiftSnapshot: new,
            reason: reason
        )
    }

    /// Persists a change log entry and pushes it onto the undo stack
    /// (clearing the redo stack, as any new operation invalidates redo history).
    private func record(_ entry: ChangeLogEntry) async throws {
        try await persistence.addChangeLogEntry(entry)
        var (undoStack, _) = try await persistence.loadUndoRedoStacks()
        undoStack.append(entry)
        try await persistence.saveUndoRedoStacks(undo: undoStack, redo: [])
    }

}
