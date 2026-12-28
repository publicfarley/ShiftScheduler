import Foundation
import OSLog

/// Actor-based repository for persisting shift types to JSON files
/// with CloudKit sync for cross-account data sharing
actor ShiftTypeRepository: Sendable {
    private static let defaultDirectory: URL = {
        let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        return paths[0].appendingPathComponent("ShiftSchedulerData", isDirectory: true)
    }()

    private let logger = Logger(subsystem: "com.functioncraft.ShiftScheduler", category: "ShiftTypeRepository")
    private let fileManager = FileManager.default
    internal let directoryURL: URL
    private let fileName = "shiftTypes.json"
    private let tombstoneFileName = "shiftTypeTombstones.json"
    /// CloudKit in the app and CLI; tests inject a store that never reaches the cloud
    private let cloudStore: any ShiftTypeCloudStore
    /// CloudKit saves and deletes started by `save` and `delete`
    private var pendingCloudWrites = PendingCloudWrites()
    /// The sync started by a read, while it runs
    private var backgroundSync: Task<Void, Never>?

    init(directoryURL: URL? = nil, cloudStore: any ShiftTypeCloudStore = CloudKitManager()) {
        self.directoryURL = directoryURL ?? Self.defaultDirectory
        self.cloudStore = cloudStore
    }

    /// Ensure the directory exists
    private func ensureDirectory() throws {
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    /// Fetch all shift types (from local cache, syncing from CloudKit in background)
    func fetchAll() async throws -> [ShiftType] {
        try ensureDirectory()

        // 1. Load from local JSON cache first (fast, doesn't block UI)
        let localShiftTypes = try fetchLocal()

        // 2. Try to sync from CloudKit in background (don't block on failure),
        // unless an earlier read's sync is still running
        if backgroundSync == nil {
            backgroundSync = Task {
                await syncFromCloudKit()
                backgroundSync = nil
            }
        }

        return localShiftTypes
    }

    /// Waits for the background sync in progress, if any.
    func finishBackgroundSync() async {
        await backgroundSync?.value
    }

    /// Fetch from local JSON cache only
    private func fetchLocal() throws -> [ShiftType] {
        let fileURL = directoryURL.appendingPathComponent(fileName)

        guard fileManager.fileExists(atPath: fileURL.path) else {
            return []
        }

        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode([ShiftType].self, from: data)
    }

    /// Fetch a single shift type by ID
    func fetch(id: UUID) async throws -> ShiftType? {
        let shiftTypes = try await fetchAll()
        return shiftTypes.first { $0.id == id }
    }

    /// Save a shift type (create or update)
    func save(_ shiftType: ShiftType) async throws {
        // Load from local cache (not full sync)
        var shiftTypes = try fetchLocal()
        if let index = shiftTypes.firstIndex(where: { $0.id == shiftType.id }) {
            shiftTypes[index] = shiftType
        } else {
            shiftTypes.append(shiftType)
        }

        // 1. Save to local JSON first (fast, reliable)
        try await saveLocal(shiftTypes)

        // A deleted shift type saved again (undo, or an edit from a device that
        // still had it) is wanted after all: lift its tombstone here and in the cloud
        var ledger = try loadLedger()
        ledger.recordResave(of: shiftType.id)
        try saveLedger(ledger)

        // 2. Sync to CloudKit (async, may fail if offline)
        startCloudWrite { repository in
            await repository.syncOneToCloudKit(shiftType)
        }
        if ledger.pendingRemovals.contains(shiftType.id) {
            startCloudWrite { repository in
                await repository.removeTombstoneFromCloudKit(shiftType.id)
            }
        }
    }

    /// Add shift types that the local file does not hold. Writes the local file only,
    /// never CloudKit: rebuilt records lack fields such as the description and must
    /// not overwrite the full records in the cloud. Existing local records win;
    /// deleted shift types are skipped.
    /// - Returns: The number of shift types added.
    @discardableResult
    func restoreMissing(_ shiftTypes: [ShiftType]) async throws -> Int {
        let local = try fetchLocal()
        // Deleted shift types are not rebuilt, even if calendar events still point to them
        let deleted = try loadLedger().hiddenIds
        let missing = ShiftTypeResolution.missingOnly(recovered: shiftTypes, existingIds: Set(local.map(\.id)).union(deleted), id: \.id)
        guard !missing.isEmpty else { return 0 }
        try await saveLocal(local + missing)
        return missing.count
    }

    /// Pull shift types from CloudKit into the local file and wait for the result.
    /// Unlike the background sync, this reports failures to the caller.
    /// - Returns: The number of records CloudKit returned.
    func pullFromCloudKit() async throws -> Int {
        try await syncWithCloudKit()
    }

    /// Delete a shift type
    func delete(id: UUID) async throws {
        var shiftTypes = try fetchLocal()
        shiftTypes.removeAll { $0.id == id }

        // 1. Delete from local JSON first, remembering the deletion so that a
        //    sync does not merge the record back in from CloudKit
        var ledger = try loadLedger()
        ledger.recordDeletion(of: id)
        try saveLedger(ledger)
        try await saveLocal(shiftTypes)

        // 2. Delete from CloudKit, and tell other devices through a tombstone
        startCloudWrite { repository in
            await repository.deleteOneFromCloudKit(id)
        }
        startCloudWrite { repository in
            await repository.uploadTombstoneToCloudKit(id)
        }
    }

    /// Save all shift types to local JSON
    private func saveLocal(_ shiftTypes: [ShiftType]) async throws {
        try ensureDirectory()
        let fileURL = directoryURL.appendingPathComponent(fileName)
        let data = try JSONEncoder().encode(shiftTypes)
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
            try await cloudStore.saveShiftTypeTombstone(id: id)
            var ledger = try loadLedger()
            ledger.markUploaded(id)
            try saveLedger(ledger)
            return nil
        } catch {
            logger.warning("Failed to write ShiftType tombstone to CloudKit: \(error.localizedDescription)")
            return CloudWriteFailure(action: "Record deletion of shift type \(id.uuidString)", message: error.localizedDescription)
        }
    }

    /// Removes the tombstone of a shift type that was saved again. On failure the
    /// ledger keeps the removal pending, and the next sync tries again.
    private func removeTombstoneFromCloudKit(_ id: UUID) async -> CloudWriteFailure? {
        do {
            try await cloudStore.deleteShiftTypeTombstone(id: id)
            var ledger = try loadLedger()
            ledger.markRemoved(id)
            try saveLedger(ledger)
            return nil
        } catch {
            logger.warning("Failed to remove ShiftType tombstone from CloudKit: \(error.localizedDescription)")
            return CloudWriteFailure(action: "Restore shift type \(id.uuidString)", message: error.localizedDescription)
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

        let cloudShiftTypes = try await cloudStore.fetchAllShiftTypes()
        let cloudTombstones: Set<UUID>
        do {
            cloudTombstones = try await cloudStore.fetchShiftTypeTombstones()
        } catch {
            // Local deletions still apply; e.g. the Tombstone record type is not deployed yet
            logger.warning("Failed to fetch ShiftType tombstones from CloudKit: \(error.localizedDescription)")
            cloudTombstones = []
        }

        var ledger = try loadLedger()
        ledger.absorbCloudTombstones(cloudTombstones)
        try saveLedger(ledger)
        try await mergeFromCloud(cloudShiftTypes, hiding: ledger.hiddenIds)
        return cloudShiftTypes.count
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
    private func startCloudWrite(_ write: @escaping @Sendable (isolated ShiftTypeRepository) async -> CloudWriteFailure?) {
        let key = pendingCloudWrites.reserveKey()
        let task = Task {
            let failure = await write(self)
            self.pendingCloudWrites.finish(key: key, failure: failure)
        }
        pendingCloudWrites.add(task, key: key)
    }

    /// Sync a single shift type to CloudKit
    private func syncOneToCloudKit(_ shiftType: ShiftType) async -> CloudWriteFailure? {
        do {
            try await cloudStore.saveShiftType(shiftType)
            logger.debug("Synced ShiftType to CloudKit: \(shiftType.title)")
            return nil
        } catch {
            logger.warning("Failed to sync ShiftType to CloudKit (offline?): \(error.localizedDescription)")
            return CloudWriteFailure(action: "Save shift type '\(shiftType.title)'", message: error.localizedDescription)
        }
    }

    /// Delete a shift type from CloudKit
    private func deleteOneFromCloudKit(_ id: UUID) async -> CloudWriteFailure? {
        do {
            try await cloudStore.deleteShiftType(id: id)
            logger.debug("Deleted ShiftType from CloudKit: \(id)")
            return nil
        } catch {
            logger.warning("Failed to delete ShiftType from CloudKit (offline?): \(error.localizedDescription)")
            return CloudWriteFailure(action: "Delete shift type \(id.uuidString)", message: error.localizedDescription)
        }
    }

    /// Merge CloudKit results into the local cache **without destroying local-only data.**
    ///
    /// `fetchAllShiftTypes()` returns an empty array (not an error) whenever the
    /// public database has no records for the current iCloud account, records fail
    /// to decode, or a query is throttled. Writing that empty array straight to
    /// disk wipes the user's shift types and blanks every calendar view (see
    /// DATA_LOSS_INCIDENT_REPORT.md). Guard against it and union by id instead.
    ///
    /// Deleted shift types (`hiddenIds`) are left out of the cloud results and
    /// removed from the local file, whichever device deleted them.
    private func mergeFromCloud(_ cloudShiftTypes: [ShiftType], hiding hiddenIds: Set<UUID>) async throws {
        let local = try fetchLocal()

        if cloudShiftTypes.isEmpty, !local.isEmpty {
            logger.warning("CloudKit returned 0 ShiftTypes but local cache has \(local.count); keeping local data")
        }

        // Union by id; CloudKit wins field-level conflicts. Local-only entries are
        // preserved; only a tombstone removes a record.
        var merged: [UUID: ShiftType] = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for shiftType in cloudShiftTypes {
            merged[shiftType.id] = shiftType
        }
        for id in hiddenIds {
            merged[id] = nil
        }

        let mergedList = Array(merged.values).sorted { $0.title < $1.title }
        let localSorted = local.sorted { $0.title < $1.title }
        let encoder = JSONEncoder()
        if let a = try? encoder.encode(mergedList), let b = try? encoder.encode(localSorted), a == b {
            logger.debug("CloudKit sync produced no changes for ShiftTypes")
            return
        }

        try await saveLocal(mergedList)
        logger.debug("Merged \(cloudShiftTypes.count) CloudKit ShiftTypes into local cache (now \(mergedList.count))")
    }

    /// Sync all shift types from CloudKit to local cache
    private func syncFromCloudKit() async {
        do {
            _ = try await syncWithCloudKit()
        } catch {
            logger.warning("Failed to sync ShiftTypes from CloudKit (offline?): \(error.localizedDescription)")
        }
    }
}
