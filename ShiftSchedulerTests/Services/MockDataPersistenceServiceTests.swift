import Testing
import Foundation
@testable import ShiftScheduler

@Suite("MockDataPersistenceService Tests")
@MainActor
struct MockDataPersistenceServiceTests {

    // MARK: - Fixtures

    private static func date(_ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        let components = DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: 2025, month: 10, day: day, hour: 12
        )
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    private static let userId = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA") ?? UUID()
    private static let locationA = Location(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID(),
        name: "Hospital", address: "1 Main St"
    )
    private static let locationB = Location(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID(),
        name: "Clinic", address: "2 Side St"
    )
    private static let dayType = ShiftType(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000011") ?? UUID(),
        symbol: "sun.max", duration: .allDay, title: "Day",
        description: "Day shift", location: locationA
    )
    private static let nightType = ShiftType(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000012") ?? UUID(),
        symbol: "moon", duration: .allDay, title: "Night",
        description: "Night shift", location: locationB
    )

    private static func entry(_ n: Int, day: Int) -> ChangeLogEntry {
        ChangeLogEntry(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000001\(String(format: "%02d", n))") ?? UUID(),
            timestamp: date(day),
            userId: userId,
            userDisplayName: "Tester",
            changeType: .created,
            scheduledShiftDate: date(day)
        )
    }

    private static let profile = UserProfile(userId: userId, displayName: "Tester")

    private static func makeService() -> MockDataPersistenceService {
        let dataSet = MockDataSet(
            locations: [locationA, locationB],
            shiftTypes: [dayType, nightType],
            scheduledShifts: [],
            changeLogEntries: [entry(1, day: 1), entry(2, day: 10), entry(3, day: 20)]
        )
        return MockDataPersistenceService(dataSet: dataSet, userProfile: profile)
    }

    // MARK: - Loads

    @Test("Loads return seeded data")
    func loadsReturnSeededData() async throws {
        let service = Self.makeService()
        #expect(try await service.loadShiftTypes() == [Self.dayType, Self.nightType])
        #expect(try await service.loadLocations() == [Self.locationA, Self.locationB])
        #expect(try await service.loadChangeLogEntries().count == 3)
    }

    // MARK: - Upsert / delete

    @Test("Save shift type upserts by id")
    func saveShiftTypeUpserts() async throws {
        let service = Self.makeService()
        var edited = Self.dayType
        edited.title = "Day (edited)"
        try await service.saveShiftType(edited)
        let extra = ShiftType(symbol: "star", duration: .allDay, title: "Extra", description: "", location: Self.locationA)
        try await service.saveShiftType(extra)

        let types = try await service.loadShiftTypes()
        #expect(types.count == 3)
        #expect(types.first?.title == "Day (edited)")
        #expect(types.last?.id == extra.id)
    }

    @Test("Save location upserts by id")
    func saveLocationUpserts() async throws {
        let service = Self.makeService()
        var edited = Self.locationA
        edited.name = "Renamed"
        try await service.saveLocation(edited)
        try await service.saveLocation(Location(name: "New", address: ""))

        let locations = try await service.loadLocations()
        #expect(locations.count == 3)
        #expect(locations.first?.name == "Renamed")
    }

    @Test("Delete removes by id")
    func deleteRemovesById() async throws {
        let service = Self.makeService()
        try await service.deleteShiftType(id: Self.dayType.id)
        try await service.deleteLocation(id: Self.locationB.id)
        #expect(try await service.loadShiftTypes() == [Self.nightType])
        #expect(try await service.loadLocations() == [Self.locationA])
    }

    // MARK: - Cascade

    @Test("updateShiftTypesWithLocation updates only referencing types")
    func updateShiftTypesWithLocationCascades() async throws {
        let service = Self.makeService()
        var renamed = Self.locationA
        renamed.name = "Hospital North"

        let updated = try await service.updateShiftTypesWithLocation(renamed)
        #expect(updated.map(\.id) == [Self.dayType.id])
        #expect(updated.first?.location.name == "Hospital North")

        let types = try await service.loadShiftTypes()
        #expect(types.first?.location.name == "Hospital North")
        #expect(types.last?.location == Self.locationB)
    }

    @Test("updateShiftTypesWithLocation returns empty for unreferenced location")
    func updateShiftTypesWithUnreferencedLocation() async throws {
        let service = Self.makeService()
        let updated = try await service.updateShiftTypesWithLocation(Location(name: "Nowhere", address: ""))
        #expect(updated.isEmpty)
    }

    // MARK: - restoreMissing

    @Test("restoreMissing adds only absent items and counts them")
    func restoreMissingCounts() async throws {
        let service = Self.makeService()
        let newLocation = Location(name: "Depot", address: "")
        let newType = ShiftType(symbol: "star", duration: .allDay, title: "Extra", description: "", location: newLocation)
        let counts = try await service.restoreMissing(
            shiftTypes: [Self.dayType, newType],
            locations: [Self.locationA, newLocation]
        )
        #expect(counts.shiftTypes == 1)
        #expect(counts.locations == 1)
        #expect(try await service.loadShiftTypes().count == 3)
        #expect(try await service.loadLocations().count == 3)
    }

    // MARK: - Change log

    @Test("Change log add and delete")
    func changeLogAddDelete() async throws {
        let service = Self.makeService()
        let added = Self.entry(4, day: 25)
        try await service.addChangeLogEntry(added)
        try await service.addMultipleChangeLogEntries([Self.entry(5, day: 26), Self.entry(6, day: 27)])
        #expect(try await service.loadChangeLogEntries().count == 6)
        #expect(try await service.loadChangeLogEntries().contains(added))

        try await service.deleteChangeLogEntry(id: added.id)
        let remaining = try await service.loadChangeLogEntries()
        #expect(remaining.count == 5)
        #expect(!remaining.contains(added))
    }

    @Test("Purge removes entries strictly older than cutoff and reports count")
    func changeLogPurge() async throws {
        let service = Self.makeService()
        let purged = try await service.purgeOldChangeLogEntries(olderThan: Self.date(10))
        #expect(purged == 1)
        let remaining = try await service.loadChangeLogEntries()
        #expect(remaining.map(\.timestamp) == [Self.date(10), Self.date(20)])

        let none = try await service.purgeOldChangeLogEntries(olderThan: Self.date(5))
        #expect(none == 0)
    }

    @Test("Metadata reports count and oldest date")
    func changeLogMetadata() async throws {
        let service = Self.makeService()
        let metadata = try await service.getChangeLogMetadata()
        #expect(metadata.count == 3)
        #expect(metadata.oldestDate == Self.date(1))

        _ = try await service.purgeOldChangeLogEntries(olderThan: Self.date(30))
        let empty = try await service.getChangeLogMetadata()
        #expect(empty.count == 0)
        #expect(empty.oldestDate == nil)
    }

    // MARK: - Undo / redo

    @Test("Undo/redo stacks start empty and round trip")
    func undoRedoRoundTrip() async throws {
        let service = Self.makeService()
        let initial = try await service.loadUndoRedoStacks()
        #expect(initial.undo.isEmpty)
        #expect(initial.redo.isEmpty)

        let undo = [Self.entry(7, day: 2)]
        let redo = [Self.entry(8, day: 3), Self.entry(9, day: 4)]
        try await service.saveUndoRedoStacks(undo: undo, redo: redo)
        let loaded = try await service.loadUndoRedoStacks()
        #expect(loaded.undo == undo)
        #expect(loaded.redo == redo)
    }

    // MARK: - Profile

    @Test("Profile starts as provided and round trips")
    func profileRoundTrip() async throws {
        let service = Self.makeService()
        #expect(try await service.loadUserProfile() == Self.profile)

        var updated = Self.profile
        updated.displayName = "Renamed"
        updated.autoPurgeEnabled = false
        try await service.saveUserProfile(updated)
        #expect(try await service.loadUserProfile() == updated)
    }

    // MARK: - CloudKit

    @Test("pullFromCloudKit returns zeros and changes nothing")
    func pullFromCloudKitReturnsZeros() async throws {
        let service = Self.makeService()
        let result = try await service.pullFromCloudKit()
        #expect(result.shiftTypes == 0)
        #expect(result.locations == 0)
        #expect(try await service.loadShiftTypes().count == 2)
        #expect(try await service.loadLocations().count == 2)
    }
}
