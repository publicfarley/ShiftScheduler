import Foundation

/// In-memory persistence used by Mock Data Mode.
///
/// Seeded from a `MockDataSet`; every write mutates memory only, so the user can
/// play with the canned data without touching files, UserDefaults, CloudKit or
/// the real repositories. State is discarded when mock mode is turned off.
actor MockDataPersistenceService: PersistenceServiceProtocol {
    private var shiftTypes: [ShiftType]
    private var locations: [Location]
    private var changeLogEntries: [ChangeLogEntry]
    private var undoStack: [ChangeLogEntry] = []
    private var redoStack: [ChangeLogEntry] = []
    private var userProfile: UserProfile

    init(dataSet: MockDataSet, userProfile: UserProfile) {
        self.shiftTypes = dataSet.shiftTypes
        self.locations = dataSet.locations
        self.changeLogEntries = dataSet.changeLogEntries
        self.userProfile = userProfile
    }

    // MARK: - Shift Types

    func loadShiftTypes() async throws -> [ShiftType] {
        shiftTypes
    }

    func saveShiftType(_ shiftType: ShiftType) async throws {
        if let index = shiftTypes.firstIndex(where: { $0.id == shiftType.id }) {
            shiftTypes[index] = shiftType
        } else {
            shiftTypes.append(shiftType)
        }
    }

    func deleteShiftType(id: UUID) async throws {
        shiftTypes.removeAll { $0.id == id }
    }

    /// Replaces the embedded location on every shift type referencing it.
    /// Returns the updated shift types, or `[]` when none reference the location.
    func updateShiftTypesWithLocation(_ location: Location) async throws -> [ShiftType] {
        var updated: [ShiftType] = []
        for index in shiftTypes.indices where shiftTypes[index].location.id == location.id {
            shiftTypes[index].location = location
            updated.append(shiftTypes[index])
        }
        return updated
    }

    // MARK: - Locations

    func loadLocations() async throws -> [Location] {
        locations
    }

    func saveLocation(_ location: Location) async throws {
        if let index = locations.firstIndex(where: { $0.id == location.id }) {
            locations[index] = location
        } else {
            locations.append(location)
        }
    }

    func deleteLocation(id: UUID) async throws {
        locations.removeAll { $0.id == id }
    }

    // MARK: - Recovery and cloud pull

    /// Adds locations and shift types whose ids are not already present.
    func restoreMissing(shiftTypes newTypes: [ShiftType], locations newLocations: [Location]) async throws -> (shiftTypes: Int, locations: Int) {
        var addedLocations = 0
        for location in newLocations where !locations.contains(where: { $0.id == location.id }) {
            locations.append(location)
            addedLocations += 1
        }
        var addedTypes = 0
        for shiftType in newTypes where !shiftTypes.contains(where: { $0.id == shiftType.id }) {
            shiftTypes.append(shiftType)
            addedTypes += 1
        }
        return (addedTypes, addedLocations)
    }

    func pullFromCloudKit() async throws -> (shiftTypes: Int, locations: Int) {
        (0, 0)
    }

    // MARK: - Change Log

    func loadChangeLogEntries() async throws -> [ChangeLogEntry] {
        changeLogEntries
    }

    func addChangeLogEntry(_ entry: ChangeLogEntry) async throws {
        upsert(entry)
    }

    func addMultipleChangeLogEntries(_ entries: [ChangeLogEntry]) async throws {
        for entry in entries {
            upsert(entry)
        }
    }

    func deleteChangeLogEntry(id: UUID) async throws {
        changeLogEntries.removeAll { $0.id == id }
    }

    /// Removes entries with a timestamp strictly before the cutoff; returns how many.
    func purgeOldChangeLogEntries(olderThan cutoffDate: Date) async throws -> Int {
        let before = changeLogEntries.count
        changeLogEntries.removeAll { $0.timestamp < cutoffDate }
        return before - changeLogEntries.count
    }

    func getChangeLogMetadata() async throws -> (count: Int, oldestDate: Date?) {
        (changeLogEntries.count, changeLogEntries.map(\.timestamp).min())
    }

    private func upsert(_ entry: ChangeLogEntry) {
        if let index = changeLogEntries.firstIndex(where: { $0.id == entry.id }) {
            changeLogEntries[index] = entry
        } else {
            changeLogEntries.append(entry)
        }
    }

    // MARK: - Undo/Redo Stacks

    func loadUndoRedoStacks() async throws -> (undo: [ChangeLogEntry], redo: [ChangeLogEntry]) {
        (undoStack, redoStack)
    }

    func saveUndoRedoStacks(undo: [ChangeLogEntry], redo: [ChangeLogEntry]) async throws {
        undoStack = undo
        redoStack = redo
    }

    // MARK: - User Profile

    func loadUserProfile() async throws -> UserProfile {
        userProfile
    }

    func saveUserProfile(_ profile: UserProfile) async throws {
        userProfile = profile
    }
}
