import Testing
import Foundation
@testable import ShiftSchedulerCLI

// The CLI exits as soon as a command prints its result. These tests check that
// the CloudKit writes a repository queues can be waited for before that, and that
// their failures are reported instead of only logged.

@Suite("Waiting for CloudKit writes")
struct CloudWriteTests {
    @Test("A shift type delete reaches the cloud before finishCloudWrites returns")
    func deleteReachesCloud() async throws {
        let directory = makeTemporaryDataDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecordingCloudStore()
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)

        try await repository.delete(id: Fixture.dayShift.id)
        let failures = await repository.finishCloudWrites()

        #expect(await store.calls == [.deleteShiftType(Fixture.dayShift.id)])
        #expect(failures.isEmpty)
    }

    @Test("A location save is waited for too")
    func saveIsWaitedFor() async throws {
        let directory = makeTemporaryDataDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecordingCloudStore()
        let repository = LocationRepository(directoryURL: directory, cloudStore: store)

        try await repository.save(Fixture.clinic)
        _ = await repository.finishCloudWrites()

        #expect(await store.calls == [.saveLocation(Fixture.clinic.id)])
    }

    @Test("A failed cloud write is reported, not swallowed")
    func failuresAreReported() async throws {
        let directory = makeTemporaryDataDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: ThrowingCloudStore(message: "iCloud is offline"))

        try await repository.save(Fixture.dayShift)
        let failures = await repository.finishCloudWrites()

        #expect(failures.count == 1)
        #expect(failures.first?.message == "iCloud is offline")
    }

    @Test("With nothing queued there are no failures")
    func nothingQueued() async {
        let directory = makeTemporaryDataDirectory()
        let repository = LocationRepository(directoryURL: directory, cloudStore: RecordingCloudStore())

        let failures = await repository.finishCloudWrites()

        #expect(failures.isEmpty)
    }

    @Test("The controller waits on both repositories and combines their failures")
    func controllerWaitsOnBoth() async throws {
        let directory = makeTemporaryDataDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecordingCloudStore()
        let controller = CLIController(
            shiftTypeRepository: ShiftTypeRepository(directoryURL: directory, cloudStore: ThrowingCloudStore(message: "iCloud is offline")),
            locationRepository: LocationRepository(directoryURL: directory, cloudStore: store),
            dataDirectory: directory,
            calendar: FakeCalendar()
        )

        try await controller.persistence.saveShiftType(Fixture.dayShift)
        try await controller.deleteLocation(Fixture.clinic)
        let failures = await controller.finishCloudWrites()

        #expect(await store.calls == [.deleteLocation(Fixture.clinic.id)])
        #expect(failures.map(\.message) == ["iCloud is offline"])
    }
}
