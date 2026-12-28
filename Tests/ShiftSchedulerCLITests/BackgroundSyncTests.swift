import Testing
import Foundation
@testable import ShiftSchedulerCLI

// Every read of the shift types used to start its own CloudKit sync, so loading
// a schedule started one per shift.

@Suite("Shift type background sync")
struct ShiftTypeBackgroundSyncTests {
    @Test("Reads made while a sync is running don't start another")
    func readsShareOneSync() async throws {
        let directory = makeTemporaryDataDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HeldCloudStore()
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)

        for _ in 0..<50 {
            _ = try await repository.fetchAll()
        }
        await store.release()
        await repository.finishBackgroundSync()

        #expect(await store.fetchCount == 1)
    }

    @Test("A read after a sync finishes starts a new one")
    func laterReadSyncsAgain() async throws {
        let directory = makeTemporaryDataDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = HeldCloudStore()
        await store.release()
        let repository = ShiftTypeRepository(directoryURL: directory, cloudStore: store)

        _ = try await repository.fetchAll()
        await repository.finishBackgroundSync()
        _ = try await repository.fetchAll()
        await repository.finishBackgroundSync()

        #expect(await store.fetchCount == 2)
    }
}

/// A cloud store that holds every fetch open until `release()`.
private actor HeldCloudStore: ShiftTypeCloudStore {
    private(set) var fetchCount = 0
    private var isReleased = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func release() {
        isReleased = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func fetchAllShiftTypes() async throws -> [ShiftType] {
        fetchCount += 1
        if !isReleased {
            await withCheckedContinuation { waiting.append($0) }
        }
        return []
    }

    func saveShiftType(_ shiftType: ShiftType) async throws {}
    func deleteShiftType(id: UUID) async throws {}
    func fetchShiftTypeTombstones() async throws -> Set<UUID> { [] }
    func saveShiftTypeTombstone(id: UUID) async throws {}
    func deleteShiftTypeTombstone(id: UUID) async throws {}
}
