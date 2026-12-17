import Foundation

/// Where shift types are synced in the cloud. `CloudKitManager` is the real one;
/// tests inject their own so their records never reach the CloudKit container.
nonisolated protocol ShiftTypeCloudStore: Sendable {
    func fetchAllShiftTypes() async throws -> [ShiftType]
    func saveShiftType(_ shiftType: ShiftType) async throws
    func deleteShiftType(id: UUID) async throws
}

/// Where locations are synced in the cloud. `CloudKitManager` is the real one;
/// tests inject their own so their records never reach the CloudKit container.
nonisolated protocol LocationCloudStore: Sendable {
    func fetchAllLocations() async throws -> [Location]
    func saveLocation(_ location: Location) async throws
    func deleteLocation(id: UUID) async throws
}

extension CloudKitManager: ShiftTypeCloudStore, LocationCloudStore {}
