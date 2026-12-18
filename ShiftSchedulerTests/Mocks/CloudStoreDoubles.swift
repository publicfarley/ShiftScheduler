import Foundation

@testable import ShiftScheduler

/// A cloud store that does nothing: keeps test records out of the real CloudKit container.
struct NoOpCloudStore: ShiftTypeCloudStore, LocationCloudStore {
    func fetchAllShiftTypes() async throws -> [ShiftType] { [] }
    func saveShiftType(_ shiftType: ShiftType) async throws {}
    func deleteShiftType(id: UUID) async throws {}
    func fetchAllLocations() async throws -> [Location] { [] }
    func saveLocation(_ location: Location) async throws {}
    func deleteLocation(id: UUID) async throws {}
    func fetchShiftTypeTombstones() async throws -> Set<UUID> { [] }
    func saveShiftTypeTombstone(id: UUID) async throws {}
    func deleteShiftTypeTombstone(id: UUID) async throws {}
    func fetchLocationTombstones() async throws -> Set<UUID> { [] }
    func saveLocationTombstone(id: UUID) async throws {}
    func deleteLocationTombstone(id: UUID) async throws {}
}

/// A cloud store that records uploads and deletes, and lets a test wait for them.
@MainActor
final class RecordingCloudStore: ShiftTypeCloudStore, LocationCloudStore {
    enum Call: Hashable, Sendable {
        case saveShiftType(UUID)
        case deleteShiftType(UUID)
        case saveLocation(UUID)
        case deleteLocation(UUID)
    }

    private var calls: [Call] = []
    private var waiters: [(count: Int, continuation: CheckedContinuation<[Call], Never>)] = []

    /// Returns once at least `count` calls have been recorded.
    func waitForCalls(_ count: Int) async -> [Call] {
        if calls.count >= count { return calls }
        return await withCheckedContinuation { waiters.append((count, $0)) }
    }

    private func record(_ call: Call) {
        calls.append(call)
        let ready = waiters.filter { calls.count >= $0.count }
        waiters.removeAll { calls.count >= $0.count }
        for waiter in ready { waiter.continuation.resume(returning: calls) }
    }

    private func recordSave(_ shiftType: ShiftType) { record(.saveShiftType(shiftType.id)) }
    private func recordSave(_ location: Location) { record(.saveLocation(location.id)) }

    // The cloud store protocols are nonisolated; each call hops onto the main actor to record
    nonisolated func fetchAllShiftTypes() async throws -> [ShiftType] { [] }
    nonisolated func saveShiftType(_ shiftType: ShiftType) async throws { await recordSave(shiftType) }
    nonisolated func deleteShiftType(id: UUID) async throws { await record(.deleteShiftType(id)) }
    nonisolated func fetchAllLocations() async throws -> [Location] { [] }
    nonisolated func saveLocation(_ location: Location) async throws { await recordSave(location) }
    nonisolated func deleteLocation(id: UUID) async throws { await record(.deleteLocation(id)) }
    // Tombstone writes are not recorded; the CLI package's tombstone tests cover them
    nonisolated func fetchShiftTypeTombstones() async throws -> Set<UUID> { [] }
    nonisolated func saveShiftTypeTombstone(id: UUID) async throws {}
    nonisolated func deleteShiftTypeTombstone(id: UUID) async throws {}
    nonisolated func fetchLocationTombstones() async throws -> Set<UUID> { [] }
    nonisolated func saveLocationTombstone(id: UUID) async throws {}
    nonisolated func deleteLocationTombstone(id: UUID) async throws {}
}
