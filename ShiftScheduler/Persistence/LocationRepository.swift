import Foundation
import OSLog

/// Actor-based repository for persisting locations to JSON files
/// with CloudKit sync for cross-account data sharing
actor LocationRepository: Sendable {
    private static let defaultDirectory: URL = {
        let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        return paths[0].appendingPathComponent("ShiftSchedulerData", isDirectory: true)
    }()

    private let logger = Logger(subsystem: "com.functioncraft.ShiftScheduler", category: "LocationRepository")
    private let fileManager = FileManager.default
    internal let directoryURL: URL
    private let fileName = "locations.json"
    private let tombstoneFileName = "locationTombstones.json"
    /// CloudKit in the app and CLI; tests inject a store that never reaches the cloud
    private let cloudStore: any LocationCloudStore
    /// CloudKit saves and deletes started by `save` and `delete`
    private var pendingCloudWrites = PendingCloudWrites()

    init(directoryURL: URL? = nil, cloudStore: any LocationCloudStore = CloudKitManager()) {
        self.directoryURL = directoryURL ?? Self.defaultDirectory
        self.cloudStore = cloudStore
    }

    /// Ensure the directory exists
    private func ensureDirectory() throws {
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    /// Fetch all locations (from local cache, syncing from CloudKit in background)
    func fetchAll() async throws -> [Location] {
        try ensureDirectory()

        // 1. Load from local JSON cache first (fast, doesn't block UI)
        let localLocations = try fetchLocal()

        // 2. Try to sync from CloudKit in background (don't block on failure)
        Task {
            await syncFromCloudKit()
        }

        return localLocations
    }

    /// Fetch from local JSON cache only
    private func fetchLocal() throws -> [Location] {
        let fileURL = directoryURL.appendingPathComponent(fileName)

        guard fileManager.fileExists(atPath: fileURL.path) else {
            return []
        }

        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([Location].self, from: data)
    }

    /// Fetch a single location by ID
    func fetch(id: UUID) async throws -> Location? {
        let locations = try await fetchAll()
        return locations.first { $0.id == id }
    }

    /// Save a location (create or update)
    func save(_ location: Location) async throws {
        // Load from local cache (not full sync)
        var locations = try fetchLocal()
        if let index = locations.firstIndex(where: { $0.id == location.id }) {
            locations[index] = location
        } else {
            locations.append(location)
        }

        // 1. Save to local JSON first (fast, reliable)
        try await saveLocal(locations)

        // A deleted location saved again is wanted after all: lift its tombstone
        var ledger = try loadLedger()
        ledger.recordResave(of: location.id)
        try saveLedger(ledger)

        // 2. Sync to CloudKit (async, may fail if offline)
        startCloudWrite { repository in
            await repository.syncOneToCloudKit(location)
        }
        if ledger.pendingRemovals.contains(location.id) {
            startCloudWrite { repository in
                await repository.removeTombstoneFromCloudKit(location.id)
            }
        }
    }

    /// Add locations that the local file does not hold. Writes the local file only,
    /// never CloudKit. Existing local records win; deleted locations are skipped.
    /// - Returns: The number of locations added.
    @discardableResult
    func restoreMissing(_ locations: [Location]) async throws -> Int {
        let local = try fetchLocal()
        // Deleted locations are not rebuilt, even if calendar events still point to them
        let deleted = try loadLedger().hiddenIds
        let missing = ShiftTypeResolution.missingOnly(recovered: locations, existingIds: Set(local.map(\.id)).union(deleted), id: \.id)
        guard !missing.isEmpty else { return 0 }
        try await saveLocal(local + missing)
        return missing.count
    }

    /// Pull locations from CloudKit into the local file and wait for the result.
    /// - Returns: The number of records CloudKit returned.
    func pullFromCloudKit() async throws -> Int {
        try await syncWithCloudKit()
    }

    /// Delete a location
    func delete(id: UUID) async throws {
        var locations = try fetchLocal()
        locations.removeAll { $0.id == id }

        // 1. Delete from local JSON first, remembering the deletion so that a
        //    sync does not merge the record back in from CloudKit
        var ledger = try loadLedger()
        ledger.recordDeletion(of: id)
        try saveLedger(ledger)
        try await saveLocal(locations)

        // 2. Delete from CloudKit, and tell other devices through a tombstone
        startCloudWrite { repository in
            await repository.deleteOneFromCloudKit(id)
        }
        startCloudWrite { repository in
            await repository.uploadTombstoneToCloudKit(id)
        }
    }

    /// Save all locations to local JSON
    private func saveLocal(_ locations: [Location]) async throws {
        try ensureDirectory()
        let fileURL = directoryURL.appendingPathComponent(fileName)
        let data = try JSONEncoder().encode(locations)
        try data.write(to: fileURL, options: .atomic)
    }

    // MARK: - Tombstones

    private func loadLedger() throws -> TombstoneLedger {
        try TombstoneLedger.load(from: directoryURL.appendingPathComponent(tombstoneFileName))
    }

    private func saveLedger(_ ledger: TombstoneLedger) throws {
        try ensureDirectory()
        try ledger.write(to: directoryURL.appendingPathComponent(tombstoneFileName))
    }

    /// Writes a deletion's tombstone to CloudKit. On failure the ledger keeps it
    /// pending, and the next sync tries again.
    private func uploadTombstoneToCloudKit(_ id: UUID) async -> CloudWriteFailure? {
        do {
            try await cloudStore.saveLocationTombstone(id: id)
            var ledger = try loadLedger()
            ledger.markUploaded(id)
            try saveLedger(ledger)
            return nil
        } catch {
            logger.warning("Failed to write Location tombstone to CloudKit: \(error.localizedDescription)")
            return CloudWriteFailure(action: "Record deletion of location \(id.uuidString)", message: error.localizedDescription)
        }
    }

    /// Removes the tombstone of a location that was saved again. On failure the
    /// ledger keeps the removal pending, and the next sync tries again.
    private func removeTombstoneFromCloudKit(_ id: UUID) async -> CloudWriteFailure? {
        do {
            try await cloudStore.deleteLocationTombstone(id: id)
            var ledger = try loadLedger()
            ledger.markRemoved(id)
            try saveLedger(ledger)
            return nil
        } catch {
            logger.warning("Failed to remove Location tombstone from CloudKit: \(error.localizedDescription)")
            return CloudWriteFailure(action: "Restore location \(id.uuidString)", message: error.localizedDescription)
        }
    }

    /// Retries tombstone writes that failed earlier, then fetches records and
    /// tombstones and merges them into the local file.
    /// - Returns: The number of records CloudKit returned.
    private func syncWithCloudKit() async throws -> Int {
        let pending = try loadLedger()
        for id in pending.pendingUploads {
            _ = await uploadTombstoneToCloudKit(id)
        }
        for id in pending.pendingRemovals {
            _ = await removeTombstoneFromCloudKit(id)
        }

        let cloudLocations = try await cloudStore.fetchAllLocations()
        let cloudTombstones: Set<UUID>
        do {
            cloudTombstones = try await cloudStore.fetchLocationTombstones()
        } catch {
            // Local deletions still apply; e.g. the Tombstone record type is not deployed yet
            logger.warning("Failed to fetch Location tombstones from CloudKit: \(error.localizedDescription)")
            cloudTombstones = []
        }

        var ledger = try loadLedger()
        ledger.absorbCloudTombstones(cloudTombstones)
        try saveLedger(ledger)
        try await mergeFromCloud(cloudLocations, hiding: ledger.hiddenIds)
        return cloudLocations.count
    }

    // MARK: - CloudKit Sync

    /// Waits for every CloudKit save and delete started so far and returns those
    /// that failed. The app never calls this; its writes finish in the background.
    /// The CLI calls it before exiting, so its writes are not cut off.
    func finishCloudWrites() async -> [CloudWriteFailure] {
        while let task = pendingCloudWrites.anyTask {
            await task.value
        }
        return pendingCloudWrites.takeFailures()
    }

    /// Runs a CloudKit write in the background and keeps track of it until it ends.
    private func startCloudWrite(_ write: @escaping @Sendable (isolated LocationRepository) async -> CloudWriteFailure?) {
        let key = pendingCloudWrites.reserveKey()
        let task = Task {
            let failure = await write(self)
            self.pendingCloudWrites.finish(key: key, failure: failure)
        }
        pendingCloudWrites.add(task, key: key)
    }

    /// Sync a single location to CloudKit
    private func syncOneToCloudKit(_ location: Location) async -> CloudWriteFailure? {
        do {
            try await cloudStore.saveLocation(location)
            logger.debug("Synced Location to CloudKit: \(location.name)")
            return nil
        } catch {
            logger.warning("Failed to sync Location to CloudKit (offline?): \(error.localizedDescription)")
            return CloudWriteFailure(action: "Save location '\(location.name)'", message: error.localizedDescription)
        }
    }

    /// Delete a location from CloudKit
    private func deleteOneFromCloudKit(_ id: UUID) async -> CloudWriteFailure? {
        do {
            try await cloudStore.deleteLocation(id: id)
            logger.debug("Deleted Location from CloudKit: \(id)")
            return nil
        } catch {
            logger.warning("Failed to delete Location from CloudKit (offline?): \(error.localizedDescription)")
            return CloudWriteFailure(action: "Delete location \(id.uuidString)", message: error.localizedDescription)
        }
    }

    /// Merge CloudKit results into the local cache **without destroying local-only data.**
    ///
    /// A remote empty result (no records for this iCloud account, decode failure,
    /// throttling) must never clear a populated local cache — that wipes the user's
    /// locations and breaks every calendar event that references them (see
    /// DATA_LOSS_INCIDENT_REPORT.md). Union by id instead.
    ///
    /// Deleted locations (`hiddenIds`) are left out of the cloud results and
    /// removed from the local file, whichever device deleted them.
    private func mergeFromCloud(_ cloudLocations: [Location], hiding hiddenIds: Set<UUID>) async throws {
        let local = try fetchLocal()

        if cloudLocations.isEmpty, !local.isEmpty {
            logger.warning("CloudKit returned 0 Locations but local cache has \(local.count); keeping local data")
        }

        // Union by id; only a tombstone removes a record
        var merged: [UUID: Location] = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for location in cloudLocations {
            merged[location.id] = location
        }
        for id in hiddenIds {
            merged[id] = nil
        }

        let mergedList = Array(merged.values).sorted { $0.name < $1.name }
        let localSorted = local.sorted { $0.name < $1.name }
        let encoder = JSONEncoder()
        if let a = try? encoder.encode(mergedList), let b = try? encoder.encode(localSorted), a == b {
            logger.debug("CloudKit sync produced no changes for Locations")
            return
        }

        try await saveLocal(mergedList)
        logger.debug("Merged \(cloudLocations.count) CloudKit Locations into local cache (now \(mergedList.count))")
    }

    /// Sync all locations from CloudKit to local cache
    private func syncFromCloudKit() async {
        do {
            _ = try await syncWithCloudKit()
        } catch {
            logger.warning("Failed to sync Locations from CloudKit (offline?): \(error.localizedDescription)")
        }
    }
}
