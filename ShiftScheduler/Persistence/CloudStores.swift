import Foundation

/// Where shift types are synced in the cloud. `CloudKitManager` is the real one;
/// tests inject their own so their records never reach the CloudKit container.
nonisolated protocol ShiftTypeCloudStore: Sendable {
    func fetchAllShiftTypes() async throws -> [ShiftType]
    func saveShiftType(_ shiftType: ShiftType) async throws
    func deleteShiftType(id: UUID) async throws
    /// Ids of shift types deleted on any device. See `TombstoneLedger`.
    func fetchShiftTypeTombstones() async throws -> Set<UUID>
    /// Records a deletion. Writing a tombstone that exists already succeeds.
    func saveShiftTypeTombstone(id: UUID) async throws
    /// Forgets a deletion. Removing a tombstone that does not exist succeeds.
    func deleteShiftTypeTombstone(id: UUID) async throws
}

/// Where locations are synced in the cloud. `CloudKitManager` is the real one;
/// tests inject their own so their records never reach the CloudKit container.
nonisolated protocol LocationCloudStore: Sendable {
    func fetchAllLocations() async throws -> [Location]
    func saveLocation(_ location: Location) async throws
    func deleteLocation(id: UUID) async throws
    /// Ids of locations deleted on any device. See `TombstoneLedger`.
    func fetchLocationTombstones() async throws -> Set<UUID>
    /// Records a deletion. Writing a tombstone that exists already succeeds.
    func saveLocationTombstone(id: UUID) async throws
    /// Forgets a deletion. Removing a tombstone that does not exist succeeds.
    func deleteLocationTombstone(id: UUID) async throws
}

extension CloudKitManager: ShiftTypeCloudStore, LocationCloudStore {}

/// A CloudKit write that failed after the local file was already saved.
nonisolated struct CloudWriteFailure: Sendable, Equatable {
    /// What was being written, e.g. "Save shift type 'Day Shift'".
    let action: String
    /// The cloud store's error message.
    let message: String

    var description: String { "\(action): \(message)" }
}

/// CloudKit writes a repository has started but not yet seen finish, and the
/// failures of those that have. Held as actor state by each repository.
///
/// The app never waits on these writes. The CLI does, because its process exits
/// as soon as a command prints its result, which would cancel unfinished writes.
nonisolated struct PendingCloudWrites {
    private var tasks: [Int: Task<Void, Never>] = [:]
    private var nextKey = 0
    private var failures: [CloudWriteFailure] = []

    /// Reserves the key that a new write's task is stored and finished under.
    mutating func reserveKey() -> Int {
        defer { nextKey += 1 }
        return nextKey
    }

    mutating func add(_ task: Task<Void, Never>, key: Int) {
        tasks[key] = task
    }

    /// Called by a write's task when it ends; records its failure, if any.
    mutating func finish(key: Int, failure: CloudWriteFailure?) {
        tasks[key] = nil
        if let failure { failures.append(failure) }
    }

    /// Any write still running.
    var anyTask: Task<Void, Never>? { tasks.values.first }

    /// Returns the failures recorded so far and forgets them.
    mutating func takeFailures() -> [CloudWriteFailure] {
        defer { failures = [] }
        return failures
    }
}
