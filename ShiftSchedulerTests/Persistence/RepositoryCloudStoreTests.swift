import Foundation
import Testing

@testable import ShiftScheduler

/// Repositories sync through an injected cloud store, so tests can keep their
/// records out of the real CloudKit container.
@MainActor
@Suite("Repository cloud store injection")
struct RepositoryCloudStoreTests {

    private static func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Saving a shift type uploads it through the injected cloud store")
    func shiftTypeSaveUsesInjectedStore() async throws {
        // Given
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cloud = RecordingCloudStore()
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: cloud)
        let shiftType = ShiftType(
            symbol: "T",
            duration: .allDay,
            title: "Recorded",
            description: "",
            location: Location(name: "Somewhere", address: "")
        )

        // When
        try await repository.save(shiftType)
        let calls = await cloud.waitForCalls(1)

        // Then
        #expect(calls == [.saveShiftType(shiftType.id)])
    }

    @Test("Saving and deleting a location go through the injected cloud store")
    func locationSaveAndDeleteUseInjectedStore() async throws {
        // Given
        let directory = Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cloud = RecordingCloudStore()
        let repository = LocationRepository(directoryURL: directory, cloudStore: cloud)
        let location = Location(name: "Recorded", address: "")

        // When
        try await repository.save(location)
        try await repository.delete(id: location.id)
        let calls = await cloud.waitForCalls(2)

        // Then: the uploads run in the background, so their order is not fixed
        #expect(Set(calls) == [.saveLocation(location.id), .deleteLocation(location.id)])
    }
}
