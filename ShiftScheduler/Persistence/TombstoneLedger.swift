import Foundation

/// The deletions a repository knows about, kept in a local file next to its records.
///
/// A sync merges in whatever CloudKit returns, and CloudKit keeps returning a deleted
/// record for a while (or for good, if the delete failed). Without a record of the
/// deletion, the merge brings the record back. Each deletion is also written to
/// CloudKit as a tombstone, so other devices drop the record too.
nonisolated struct TombstoneLedger: Equatable, Sendable {
    enum Status: String, Codable, Sendable {
        /// Deleted here; the cloud tombstone is not written yet.
        case pendingUpload
        /// The cloud holds the tombstone, written here or by another device.
        case uploaded
        /// Saved again after its deletion; the cloud tombstone is not removed yet.
        case pendingRemoval
    }

    private(set) var statuses: [UUID: Status] = [:]

    init(statuses: [UUID: Status] = [:]) {
        self.statuses = statuses
    }

    /// Ids whose records a merge must leave out and remove locally.
    var hiddenIds: Set<UUID> {
        Set(statuses.compactMap { $0.value == .pendingRemoval ? nil : $0.key })
    }

    /// Ids whose cloud tombstone still has to be written.
    var pendingUploads: [UUID] { ids(with: .pendingUpload) }

    /// Ids whose cloud tombstone still has to be removed.
    var pendingRemovals: [UUID] { ids(with: .pendingRemoval) }

    mutating func recordDeletion(of id: UUID) {
        statuses[id] = .pendingUpload
    }

    /// A deleted record saved again. Its tombstone upload may already be under way,
    /// so the cloud tombstone is always removed, even if it may never have been written.
    mutating func recordResave(of id: UUID) {
        guard statuses[id] != nil else { return }
        statuses[id] = .pendingRemoval
    }

    mutating func markUploaded(_ id: UUID) {
        guard statuses[id] == .pendingUpload else { return }
        statuses[id] = .uploaded
    }

    mutating func markRemoved(_ id: UUID) {
        guard statuses[id] == .pendingRemoval else { return }
        statuses[id] = nil
    }

    /// Adds the tombstones the cloud holds. A record saved again here keeps its
    /// pending removal: that save is newer than the tombstone.
    mutating func absorbCloudTombstones(_ ids: Set<UUID>) {
        for id in ids where statuses[id] == nil {
            statuses[id] = .uploaded
        }
    }

    private func ids(with status: Status) -> [UUID] {
        statuses.filter { $0.value == status }.map(\.key).sorted { $0.uuidString < $1.uuidString }
    }
}

// MARK: - Local file

nonisolated extension TombstoneLedger {
    private struct Entry: Codable {
        let id: UUID
        let status: Status
    }

    /// Reads the ledger file; a missing file is an empty ledger.
    static func load(from url: URL) throws -> TombstoneLedger {
        guard FileManager.default.fileExists(atPath: url.path) else { return TombstoneLedger() }
        let entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: url))
        return TombstoneLedger(statuses: Dictionary(entries.map { ($0.id, $0.status) }, uniquingKeysWith: { _, last in last }))
    }

    func write(to url: URL) throws {
        let entries = statuses.map { Entry(id: $0.key, status: $0.value) }.sorted { $0.id.uuidString < $1.id.uuidString }
        try JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }
}
