import Testing
import Foundation
@testable import ShiftSchedulerCLI

// A deleted shift type or location used to come back: a sync merged in whatever
// CloudKit still returned and never removed anything. Deletions now leave a
// tombstone, kept locally and in CloudKit, that every device's sync respects.
// "A sync runs" below is `pullFromCloudKit()`, the awaited form of the sync.

@Suite("Shift type tombstones")
struct ShiftTypeTombstoneTests {
    let directory = makeTemporaryDataDirectory()
    let deleted = Fixture.project

    @Test("A deleted shift type stays deleted after a sync")
    func deletedStaysDeleted() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SyncingCloudStore(shiftTypes: [deleted])
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)
        try await repository.save(deleted)

        try await repository.delete(id: deleted.id)
        _ = await repository.finishCloudWrites()
        _ = try await repository.pullFromCloudKit()

        #expect(try await repository.fetchAll().map(\.id) == [])
    }

    @Test("A delete writes a tombstone to the cloud")
    func deleteWritesTombstone() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SyncingCloudStore()
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)
        try await repository.save(deleted)

        try await repository.delete(id: deleted.id)
        _ = await repository.finishCloudWrites()

        #expect(await store.tombstoneCalls == [.saveShiftType(deleted.id)])
    }

    @Test("A deletion made on another device removes the local copy")
    func remoteDeletionArrives() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let thisDevice = ShiftTypeRepository(directoryURL: directory, cloudStore: SyncingCloudStore())
        try await thisDevice.save(deleted)
        _ = await thisDevice.finishCloudWrites()
        let store = SyncingCloudStore(shiftTypes: [deleted], shiftTypeTombstones: [deleted.id])
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)

        _ = try await repository.pullFromCloudKit()

        #expect(try await repository.fetchAll().map(\.id) == [])
    }

    @Test("Deletions survive a restart")
    func survivesRestart() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let before = ShiftTypeRepository(directoryURL: directory, cloudStore: RecordingCloudStore())
        try await before.save(deleted)
        try await before.delete(id: deleted.id)
        _ = await before.finishCloudWrites()

        let after = ShiftTypeRepository(directoryURL: directory, cloudStore: SyncingCloudStore(shiftTypes: [deleted]))
        _ = try await after.pullFromCloudKit()

        #expect(try await after.fetchAll().map(\.id) == [])
    }

    @Test("A failed tombstone write is retried by the next sync")
    func failedTombstoneIsRetried() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SyncingCloudStore(failingTombstoneSaves: 1)
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)
        try await repository.save(deleted)
        try await repository.delete(id: deleted.id)
        _ = await repository.finishCloudWrites()
        #expect(await store.tombstoneCalls == [])

        _ = try await repository.pullFromCloudKit()

        #expect(await store.tombstoneCalls == [.saveShiftType(deleted.id)])
    }

    @Test("Other shift types still merge in normally")
    func othersStillMerge() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let added = Fixture.nightShift
        let store = SyncingCloudStore(shiftTypes: [deleted, added], shiftTypeTombstones: [deleted.id])
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)

        _ = try await repository.pullFromCloudKit()

        #expect(try await repository.fetchAll().map(\.id) == [added.id])
    }

    @Test("Saving a deleted shift type again clears its tombstone")
    func resaveClearsTombstone() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SyncingCloudStore(shiftTypes: [deleted])
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)
        try await repository.save(deleted)
        try await repository.delete(id: deleted.id)
        _ = await repository.finishCloudWrites()

        try await repository.save(deleted)
        _ = await repository.finishCloudWrites()
        _ = try await repository.pullFromCloudKit()

        #expect(try await repository.fetchAll().map(\.id) == [deleted.id])
        #expect(await store.tombstoneCalls == [.saveShiftType(deleted.id), .deleteShiftType(deleted.id)])
    }
}

@Suite("Location tombstones")
struct LocationTombstoneTests {
    let directory = makeTemporaryDataDirectory()
    let deleted = Fixture.clinic

    @Test("A deleted location stays deleted after a sync")
    func deletedStaysDeleted() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SyncingCloudStore(locations: [deleted])
        let repository = LocationRepository(directoryURL: directory, cloudStore: store)
        try await repository.save(deleted)

        try await repository.delete(id: deleted.id)
        _ = await repository.finishCloudWrites()
        _ = try await repository.pullFromCloudKit()

        #expect(try await repository.fetchAll().map(\.id) == [])
    }

    @Test("A deletion made on another device removes the local copy")
    func remoteDeletionArrives() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let thisDevice = LocationRepository(directoryURL: directory, cloudStore: SyncingCloudStore())
        try await thisDevice.save(deleted)
        _ = await thisDevice.finishCloudWrites()
        let store = SyncingCloudStore(locations: [deleted], locationTombstones: [deleted.id])
        let repository = LocationRepository(directoryURL: directory, cloudStore: store)

        _ = try await repository.pullFromCloudKit()

        #expect(try await repository.fetchAll().map(\.id) == [])
    }

    @Test("Other locations still merge in normally")
    func othersStillMerge() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let added = Fixture.hospital
        let store = SyncingCloudStore(locations: [deleted, added], locationTombstones: [deleted.id])
        let repository = LocationRepository(directoryURL: directory, cloudStore: store)

        _ = try await repository.pullFromCloudKit()

        #expect(try await repository.fetchAll().map(\.id) == [added.id])
    }
}

// The CLI rebuilds shift types and locations from calendar events that point to
// ones the local file lacks (`restoreMissing`). It must not rebuild deleted ones.

@Suite("Rebuilding respects tombstones")
struct RebuildTombstoneTests {
    let directory = makeTemporaryDataDirectory()

    @Test("A deleted shift type is not rebuilt from calendar events")
    func deletedShiftTypeNotRebuilt() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: SyncingCloudStore())
        try await repository.save(Fixture.project)
        try await repository.delete(id: Fixture.project.id)
        _ = await repository.finishCloudWrites()

        let added = try await repository.restoreMissing([Fixture.project, Fixture.nightShift])

        #expect(added == 1)
        #expect(try await repository.fetchAll().map(\.id) == [Fixture.nightShift.id])
    }

    @Test("A deletion synced from another device also blocks the rebuild")
    func remoteDeletionBlocksRebuild() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SyncingCloudStore(shiftTypeTombstones: [Fixture.project.id])
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)
        _ = try await repository.pullFromCloudKit()

        let added = try await repository.restoreMissing([Fixture.project])

        #expect(added == 0)
        #expect(try await repository.fetchAll().map(\.id) == [])
    }

    @Test("A deleted location is not rebuilt from calendar events")
    func deletedLocationNotRebuilt() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = LocationRepository(directoryURL: directory, cloudStore: SyncingCloudStore())
        try await repository.save(Fixture.clinic)
        try await repository.delete(id: Fixture.clinic.id)
        _ = await repository.finishCloudWrites()

        let added = try await repository.restoreMissing([Fixture.clinic, Fixture.hospital])

        #expect(added == 1)
        #expect(try await repository.fetchAll().map(\.id) == [Fixture.hospital.id])
    }
}
