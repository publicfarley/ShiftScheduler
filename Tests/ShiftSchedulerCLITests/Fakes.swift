import Foundation
@testable import ShiftSchedulerCLI

// In-memory services for CLIController tests. Every write is recorded in
// `writes`, so a test can check that planning changes nothing.

actor FakeCalendar: CalendarServiceProtocol {
    var authorized: Bool
    var shifts: [ScheduledShift]
    /// The six-month window `loadShiftsForExtendedRange` covers; nil returns every shift.
    let extendedRange: Range<Date>?
    /// Match shifts in `loadShifts` the way EventKit matches all-day events: any
    /// whose day overlaps the range, so one shift can match two adjacent ranges.
    let matchesAllDayByOverlap: Bool
    private(set) var writes: [String] = []

    init(
        authorized: Bool = true,
        shifts: [ScheduledShift] = [],
        extendedRange: Range<Date>? = nil,
        matchesAllDayByOverlap: Bool = false
    ) {
        self.authorized = authorized
        self.shifts = shifts
        self.extendedRange = extendedRange
        self.matchesAllDayByOverlap = matchesAllDayByOverlap
    }

    func isCalendarAuthorized() async throws -> Bool { authorized }
    func requestCalendarAccess() async throws -> Bool { authorized }

    func loadShifts(from startDate: Date, to endDate: Date) async throws -> [ScheduledShift] {
        guard matchesAllDayByOverlap else {
            return shifts.filter { $0.date >= startDate && $0.date < endDate }
        }
        return shifts.filter { shift in
            let dayStart = Fixture.calendar.startOfDay(for: shift.date)
            let dayEnd = Fixture.calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
            return dayStart < endDate && dayEnd > startDate
        }
    }
    func loadShiftsForNext30Days() async throws -> [ScheduledShift] { shifts }
    func loadShiftsForCurrentMonth() async throws -> [ScheduledShift] { shifts }
    func loadShiftsForExtendedRange() async throws -> [ScheduledShift] {
        guard let extendedRange else { return shifts }
        return shifts.filter { extendedRange.contains($0.date) }
    }
    func loadShift(eventIdentifier: String) async throws -> ScheduledShift? {
        shifts.first { $0.eventIdentifier == eventIdentifier }
    }
    func loadShiftsAroundMonth(_ pivotMonth: Date, monthOffset: Int) async throws -> (shifts: [ScheduledShift], rangeStart: Date, rangeEnd: Date) {
        (shifts, pivotMonth, pivotMonth)
    }
    func loadShiftData(from startDate: Date, to endDate: Date) async throws -> [ScheduledShiftData] { [] }
    func loadShiftDataForToday() async throws -> [ScheduledShiftData] { [] }
    func loadShiftDataForTomorrow() async throws -> [ScheduledShiftData] { [] }

    func createShiftEvent(date: Date, shiftType: ShiftType, notes: String?) async throws -> ScheduledShift {
        writes.append("createShiftEvent")
        let shift = ScheduledShift(eventIdentifier: "new-\(shifts.count)", shiftType: shiftType, date: date, notes: notes)
        shifts.append(shift)
        return shift
    }
    func updateShiftEvent(eventIdentifier: String, newShiftType: ShiftType, date: Date) async throws {
        writes.append("updateShiftEvent \(eventIdentifier)")
    }
    func deleteShiftEvent(eventIdentifier: String) async throws {
        writes.append("deleteShiftEvent \(eventIdentifier)")
    }
    func moveShift(eventIdentifier: String, to date: Date) async throws {
        writes.append("moveShift \(eventIdentifier)")
    }
    func deleteMultipleShiftEvents(_ eventIdentifiers: [String]) async throws -> Int {
        writes.append("deleteMultipleShiftEvents")
        return eventIdentifiers.count
    }
    func updateEventsWithShiftType(_ shiftType: ShiftType) async throws -> Int {
        writes.append("updateEventsWithShiftType")
        return 0
    }
    func updateShiftTimes(eventIdentifier: String, from start: HourMinuteTime, to end: HourMinuteTime) async throws {
        writes.append("updateShiftTimes \(eventIdentifier)")
    }
    func updateShiftNotes(eventIdentifier: String, notes: String) async throws {
        writes.append("updateShiftNotes \(eventIdentifier)")
    }
    func resyncAllCalendarEvents() async throws -> (updated: Int, total: Int) {
        writes.append("resyncAllCalendarEvents")
        return (0, 0)
    }
    func markShiftAsSick(eventIdentifier: String, isSickDay: Bool, reason: String?) async throws {
        writes.append("markShiftAsSick")
    }
    func recoverShiftTypeData() async throws -> CalendarShiftTypeRecovery.Result {
        CalendarShiftTypeRecovery.Result(shiftTypes: [], locations: [])
    }
    func availableCalendars() async throws -> [CalendarAudit.AuditCalendar] { [] }
    func loadCalendarEvents(calendarIdentifier: String, from startDate: Date, through endDate: Date) async throws -> [CalendarAudit.ExternalEvent] { [] }
}

actor FakePersistence: PersistenceServiceProtocol {
    var shiftTypes: [ShiftType]
    var locations: [Location]
    var changeLog: [ChangeLogEntry]
    var undoStack: [ChangeLogEntry]
    var redoStack: [ChangeLogEntry]
    var profile = UserProfile(displayName: "Tester")
    private(set) var writes: [String] = []

    init(
        shiftTypes: [ShiftType] = [],
        locations: [Location] = [],
        changeLog: [ChangeLogEntry] = [],
        undoStack: [ChangeLogEntry] = [],
        redoStack: [ChangeLogEntry] = []
    ) {
        self.shiftTypes = shiftTypes
        self.locations = locations
        self.changeLog = changeLog
        self.undoStack = undoStack
        self.redoStack = redoStack
    }

    func loadShiftTypes() async throws -> [ShiftType] { shiftTypes }
    func saveShiftType(_ shiftType: ShiftType) async throws { writes.append("saveShiftType") }
    func deleteShiftType(id: UUID) async throws { writes.append("deleteShiftType") }
    func updateShiftTypesWithLocation(_ location: Location) async throws -> [ShiftType] {
        writes.append("updateShiftTypesWithLocation")
        return shiftTypes.filter { $0.location.id == location.id }
    }

    func loadLocations() async throws -> [Location] { locations }
    func saveLocation(_ location: Location) async throws { writes.append("saveLocation") }
    func deleteLocation(id: UUID) async throws { writes.append("deleteLocation") }

    func restoreMissing(shiftTypes: [ShiftType], locations: [Location]) async throws -> (shiftTypes: Int, locations: Int) {
        writes.append("restoreMissing")
        return (0, 0)
    }
    func pullFromCloudKit() async throws -> (shiftTypes: Int, locations: Int) {
        writes.append("pullFromCloudKit")
        return (0, 0)
    }

    func loadChangeLogEntries() async throws -> [ChangeLogEntry] { changeLog }
    func addChangeLogEntry(_ entry: ChangeLogEntry) async throws {
        writes.append("addChangeLogEntry")
        changeLog.append(entry)
    }
    func addMultipleChangeLogEntries(_ entries: [ChangeLogEntry]) async throws { writes.append("addMultipleChangeLogEntries") }
    func deleteChangeLogEntry(id: UUID) async throws { writes.append("deleteChangeLogEntry") }
    func purgeOldChangeLogEntries(olderThan cutoffDate: Date) async throws -> Int {
        writes.append("purgeOldChangeLogEntries")
        return 0
    }
    func getChangeLogMetadata() async throws -> (count: Int, oldestDate: Date?) { (changeLog.count, nil) }

    func loadUndoRedoStacks() async throws -> (undo: [ChangeLogEntry], redo: [ChangeLogEntry]) { (undoStack, redoStack) }
    func saveUndoRedoStacks(undo: [ChangeLogEntry], redo: [ChangeLogEntry]) async throws {
        writes.append("saveUndoRedoStacks")
        undoStack = undo
        redoStack = redo
    }

    func loadUserProfile() async throws -> UserProfile { profile }
    func saveUserProfile(_ profile: UserProfile) async throws { writes.append("saveUserProfile") }
}

// MARK: - Fixtures

enum Fixture {
    static let calendar = Calendar(identifier: .gregorian)

    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    static let hospital = Location(name: "Work", address: "237 Barton St. E.")
    static let clinic = Location(name: "Clinic", address: "1 King St.")

    static let dayShift = ShiftType(
        symbol: "D",
        duration: .scheduled(from: HourMinuteTime(hour: 7, minute: 0), to: HourMinuteTime(hour: 15, minute: 0)),
        title: "Day Shift",
        description: "",
        location: hospital
    )

    static let nightShift = ShiftType(
        symbol: "N",
        duration: .scheduled(from: HourMinuteTime(hour: 19, minute: 0), to: HourMinuteTime(hour: 7, minute: 0)),
        title: "Night Shift",
        description: "",
        location: hospital
    )

    /// A Project-style type: times are picked for each scheduled shift.
    static let project = ShiftType(
        symbol: "P",
        duration: .variable,
        title: "Project",
        description: "",
        location: hospital
    )

        static func shift(_ id: String, _ type: ShiftType, on date: Date, notes: String? = nil) -> ScheduledShift {
        ScheduledShift(eventIdentifier: id, shiftType: type, date: date, notes: notes)
    }

    static func entry(_ change: ChangeType, on date: Date, old: ShiftType? = nil, new: ShiftType? = nil, at timestamp: Date? = nil) -> ChangeLogEntry {
        ChangeLogEntry(
            timestamp: timestamp ?? date,
            userId: UUID(),
            userDisplayName: "Tester",
            changeType: change,
            scheduledShiftDate: date,
            oldShiftSnapshot: old.map(ShiftSnapshot.init(from:)),
            newShiftSnapshot: new.map(ShiftSnapshot.init(from:))
        )
    }
}

// MARK: - Cloud store doubles

/// A cloud store that records every save and delete it receives.
actor RecordingCloudStore: ShiftTypeCloudStore, LocationCloudStore {
    enum Call: Hashable, Sendable {
        case saveShiftType(UUID)
        case deleteShiftType(UUID)
        case saveLocation(UUID)
        case deleteLocation(UUID)
    }

    private(set) var calls: [Call] = []

    func fetchAllShiftTypes() async throws -> [ShiftType] { [] }
    func saveShiftType(_ shiftType: ShiftType) async throws { calls.append(.saveShiftType(shiftType.id)) }
    func deleteShiftType(id: UUID) async throws { calls.append(.deleteShiftType(id)) }
    func fetchAllLocations() async throws -> [Location] { [] }
    func saveLocation(_ location: Location) async throws { calls.append(.saveLocation(location.id)) }
    func deleteLocation(id: UUID) async throws { calls.append(.deleteLocation(id)) }
    // Tombstone writes are not recorded here; SyncingCloudStore covers them
    func fetchShiftTypeTombstones() async throws -> Set<UUID> { [] }
    func saveShiftTypeTombstone(id: UUID) async throws {}
    func deleteShiftTypeTombstone(id: UUID) async throws {}
    func fetchLocationTombstones() async throws -> Set<UUID> { [] }
    func saveLocationTombstone(id: UUID) async throws {}
    func deleteLocationTombstone(id: UUID) async throws {}
}

/// A cloud store whose every save and delete fails, as when iCloud is unreachable.
struct ThrowingCloudStore: ShiftTypeCloudStore, LocationCloudStore {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    let message: String

    func fetchAllShiftTypes() async throws -> [ShiftType] { [] }
    func saveShiftType(_ shiftType: ShiftType) async throws { throw Failure(message: message) }
    func deleteShiftType(id: UUID) async throws { throw Failure(message: message) }
    func fetchAllLocations() async throws -> [Location] { [] }
    func saveLocation(_ location: Location) async throws { throw Failure(message: message) }
    func deleteLocation(id: UUID) async throws { throw Failure(message: message) }
    func fetchShiftTypeTombstones() async throws -> Set<UUID> { [] }
    func saveShiftTypeTombstone(id: UUID) async throws { throw Failure(message: message) }
    func deleteShiftTypeTombstone(id: UUID) async throws { throw Failure(message: message) }
    func fetchLocationTombstones() async throws -> Set<UUID> { [] }
    func saveLocationTombstone(id: UUID) async throws { throw Failure(message: message) }
    func deleteLocationTombstone(id: UUID) async throws { throw Failure(message: message) }
}

/// A cloud store holding records and tombstones, as another device left them.
/// It records the tombstone writes it receives, and can fail the first few.
actor SyncingCloudStore: ShiftTypeCloudStore, LocationCloudStore {
    enum TombstoneCall: Hashable, Sendable {
        case saveShiftType(UUID)
        case deleteShiftType(UUID)
        case saveLocation(UUID)
        case deleteLocation(UUID)
    }

    struct Offline: LocalizedError {
        var errorDescription: String? { "iCloud is offline" }
    }

    private let shiftTypes: [ShiftType]
    private let locations: [Location]
    private var shiftTypeTombstones: Set<UUID>
    private var locationTombstones: Set<UUID>
    private var tombstoneSavesToFail: Int
    /// Tombstone writes that succeeded, in order.
    private(set) var tombstoneCalls: [TombstoneCall] = []

    init(
        shiftTypes: [ShiftType] = [],
        locations: [Location] = [],
        shiftTypeTombstones: Set<UUID> = [],
        locationTombstones: Set<UUID> = [],
        failingTombstoneSaves: Int = 0
    ) {
        self.shiftTypes = shiftTypes
        self.locations = locations
        self.shiftTypeTombstones = shiftTypeTombstones
        self.locationTombstones = locationTombstones
        self.tombstoneSavesToFail = failingTombstoneSaves
    }

    private func failIfScheduled() throws {
        guard tombstoneSavesToFail > 0 else { return }
        tombstoneSavesToFail -= 1
        throw Offline()
    }

    func fetchAllShiftTypes() async throws -> [ShiftType] { shiftTypes }
    func saveShiftType(_ shiftType: ShiftType) async throws {}
    func deleteShiftType(id: UUID) async throws {}
    func fetchShiftTypeTombstones() async throws -> Set<UUID> { shiftTypeTombstones }
    func saveShiftTypeTombstone(id: UUID) async throws {
        try failIfScheduled()
        shiftTypeTombstones.insert(id)
        tombstoneCalls.append(.saveShiftType(id))
    }
    func deleteShiftTypeTombstone(id: UUID) async throws {
        shiftTypeTombstones.remove(id)
        tombstoneCalls.append(.deleteShiftType(id))
    }

    func fetchAllLocations() async throws -> [Location] { locations }
    func saveLocation(_ location: Location) async throws {}
    func deleteLocation(id: UUID) async throws {}
    func fetchLocationTombstones() async throws -> Set<UUID> { locationTombstones }
    func saveLocationTombstone(id: UUID) async throws {
        try failIfScheduled()
        locationTombstones.insert(id)
        tombstoneCalls.append(.saveLocation(id))
    }
    func deleteLocationTombstone(id: UUID) async throws {
        locationTombstones.remove(id)
        tombstoneCalls.append(.deleteLocation(id))
    }
}

/// A fresh, empty data directory under the system temporary directory.
func makeTemporaryDataDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("ShiftSchedulerCLITests-\(UUID().uuidString)", isDirectory: true)
}
