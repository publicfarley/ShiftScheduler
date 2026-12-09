import Foundation

/// Thin orchestration layer over the app's services for CLI operations.
/// Not Redux: commands are one-shot, so state lives in persistence and the calendar.
final class CLIController {
    let persistence: PersistenceServiceProtocol
    let calendar: CalendarServiceProtocol
    let currentDay: CurrentDayServiceProtocol
    /// Clock for change log timestamps.
    let now: @Sendable () -> Date

    convenience init(dataDirectory: URL? = nil) {
        let cloudKit = CloudKitManager()
        let shiftTypeRepository = ShiftTypeRepository(directoryURL: dataDirectory, cloudKitManager: cloudKit)
        self.init(
            persistence: PersistenceService(
                shiftTypeRepository: shiftTypeRepository,
                locationRepository: LocationRepository(directoryURL: dataDirectory, cloudKitManager: cloudKit),
                changeLogRepository: ChangeLogRepository(directoryURL: dataDirectory),
                userProfileRepository: UserProfileRepository(directoryURL: dataDirectory)
            ),
            calendar: CalendarService(shiftTypeRepository: shiftTypeRepository),
            currentDay: CurrentDayService()
        )
    }

    init(
        persistence: PersistenceServiceProtocol,
        calendar: CalendarServiceProtocol,
        currentDay: CurrentDayServiceProtocol,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.persistence = persistence
        self.calendar = calendar
        self.currentDay = currentDay
        self.now = now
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

    func findShift(eventIdentifier: String) async throws -> ScheduledShift {
        try await requireCalendarAuthorization()
        let shifts = try await calendar.loadShiftsForExtendedRange()
        guard let match = shifts.first(where: { $0.eventIdentifier == eventIdentifier }) else {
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

    func planAddShift(date: Date, typeReference: String, notes: String?) async throws -> AddShiftPlan {
        try await requireCalendarAuthorization()
        let type = try await resolveShiftType(typeReference)
        return AddShiftPlan(date: date, shiftType: type, notes: notes)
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
        reason: String?
    ) async throws -> SwitchShiftPlan {
        let shift = try await findShift(eventIdentifier: eventIdentifier)
        let newType = try await resolveShiftType(toTypeReference)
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

    // MARK: - Undo / Redo
    //
    // Implemented against change-log snapshots. The affected calendar event is
    // located by date + shift type (event identifiers are not stored in
    // ChangeLogEntry).

    func planUndo() async throws -> HistoryStepPlan {
        let (undoStack, _) = try await persistence.loadUndoRedoStacks()
        guard let entry = undoStack.last else { throw CLIError.nothingToUndo }
        try await requireCalendarAuthorization()
        return HistoryStepPlan(direction: .undo, entry: entry, mutation: try await revertMutation(for: entry))
    }

    func planRedo() async throws -> HistoryStepPlan {
        let (_, redoStack) = try await persistence.loadUndoRedoStacks()
        guard let entry = redoStack.last else { throw CLIError.nothingToRedo }
        try await requireCalendarAuthorization()
        return HistoryStepPlan(direction: .redo, entry: entry, mutation: try await applyMutation(for: entry))
    }

    /// Makes the calendar change and moves the entry to the other stack.
    func perform(_ plan: HistoryStepPlan) async throws -> ChangeLogEntry {
        var (undoStack, redoStack) = try await persistence.loadUndoRedoStacks()
        let source = plan.direction == .undo ? undoStack : redoStack
        guard source.last?.id == plan.entry.id else {
            throw CLIError.invalidOperation("The undo history changed while the command ran; nothing was changed")
        }
        try await perform(plan.mutation)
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

    private func perform(_ mutation: CalendarMutation) async throws {
        switch mutation {
        case .create(let date, let type):
            _ = try await calendar.createShiftEvent(date: date, shiftType: type, notes: nil)
        case .update(let shift, let type):
            try await calendar.updateShiftEvent(eventIdentifier: shift.eventIdentifier, newShiftType: type, date: shift.date)
        case .delete(let shift):
            try await calendar.deleteShiftEvent(eventIdentifier: shift.eventIdentifier)
        }
    }

    /// The calendar change that reverses a change log entry (undo).
    private func revertMutation(for entry: ChangeLogEntry) async throws -> CalendarMutation {
        switch entry.changeType {
        case .switched:
            guard let old = entry.oldShiftSnapshot, let new = entry.newShiftSnapshot else {
                throw CLIError.cannotRevert("Change entry is missing shift snapshots")
            }
            let shift = try await findShift(on: entry.scheduledShiftDate, typeId: new.shiftTypeId)
            return .update(shift: shift, to: try await shiftType(from: old))
        case .created:
            guard let new = entry.newShiftSnapshot else {
                throw CLIError.cannotRevert("Change entry is missing shift snapshot")
            }
            return .delete(shift: try await findShift(on: entry.scheduledShiftDate, typeId: new.shiftTypeId))
        case .deleted:
            guard let old = entry.oldShiftSnapshot else {
                throw CLIError.cannotRevert("Change entry is missing shift snapshot")
            }
            return .create(date: entry.scheduledShiftDate, shiftType: try await shiftType(from: old))
        default:
            throw CLIError.cannotRevert("Cannot undo a '\(entry.changeType.rawValue)' operation")
        }
    }

    /// The calendar change that re-applies a change log entry (redo).
    private func applyMutation(for entry: ChangeLogEntry) async throws -> CalendarMutation {
        switch entry.changeType {
        case .switched:
            guard let old = entry.oldShiftSnapshot, let new = entry.newShiftSnapshot else {
                throw CLIError.cannotRevert("Change entry is missing shift snapshots")
            }
            let shift = try await findShift(on: entry.scheduledShiftDate, typeId: old.shiftTypeId)
            return .update(shift: shift, to: try await shiftType(from: new))
        case .created:
            guard let new = entry.newShiftSnapshot else {
                throw CLIError.cannotRevert("Change entry is missing shift snapshot")
            }
            return .create(date: entry.scheduledShiftDate, shiftType: try await shiftType(from: new))
        case .deleted:
            guard let old = entry.oldShiftSnapshot else {
                throw CLIError.cannotRevert("Change entry is missing shift snapshot")
            }
            return .delete(shift: try await findShift(on: entry.scheduledShiftDate, typeId: old.shiftTypeId))
        default:
            throw CLIError.cannotRevert("Cannot redo a '\(entry.changeType.rawValue)' operation")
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

    /// Resolves the current ShiftType for a snapshot, falling back to
    /// reconstructing it from the snapshot when the type no longer exists.
    private func shiftType(from snapshot: ShiftSnapshot) async throws -> ShiftType {
        let types = try await persistence.loadShiftTypes()
        if let match = types.first(where: { $0.id == snapshot.shiftTypeId }) {
            return match
        }
        return ShiftType(
            id: snapshot.shiftTypeId,
            symbol: snapshot.symbol,
            duration: snapshot.duration,
            title: snapshot.title,
            description: snapshot.shiftDescription,
            location: Location(
                name: snapshot.locationName ?? "Unknown Location",
                address: snapshot.locationAddress ?? ""
            )
        )
    }

    private func findShift(on date: Date, typeId: UUID) async throws -> ScheduledShift {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -1, to: date) ?? date
        let end = cal.date(byAdding: .day, value: 2, to: date) ?? date
        let shifts = try await calendar.loadShifts(from: start, to: end)
        guard let match = shifts.first(where: { cal.isDate($0.date, inSameDayAs: date) && $0.shiftType?.id == typeId }) else {
            throw CLIError.cannotRevert("No shift of the expected type found on \(OutputFormatter.dayString(date))")
        }
        return match
    }
}
