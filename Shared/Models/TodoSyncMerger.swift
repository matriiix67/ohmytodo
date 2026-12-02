import Foundation

/// Conflict-free record merger for multi-Mac iCloud Drive synchronization.
enum TodoSyncMerger {
    /// Merges local and remote todo records using last-writer-wins by `updatedAt`,
    /// preserving deletion tombstones and pruning expired tombstones.
    static func merge(
        local: [TodoItem],
        remote: [TodoItem],
        now: Date = Date(),
        tombstoneRetentionDays: Int = 30
    ) -> [TodoItem] {
        var mergedByID: [UUID: TodoItem] = [:]

        for item in local {
            if let existing = mergedByID[item.id] {
                mergedByID[item.id] = preferredRecord(existing, item)
            } else {
                mergedByID[item.id] = item
            }
        }

        for item in remote {
            if let existing = mergedByID[item.id] {
                mergedByID[item.id] = preferredRecord(existing, item)
            } else {
                mergedByID[item.id] = item
            }
        }

        let retentionInterval = TimeInterval(max(0, tombstoneRetentionDays) * 86_400)
        let cutoff = now.addingTimeInterval(-retentionInterval)

        let pruned = mergedByID.values.filter { item in
            if let deletedAt = item.deletedAt {
                return deletedAt >= cutoff
            }
            return true
        }

        return normalizedForComparison(pruned)
    }

    /// Deterministically orders records by UUID string for equality comparison.
    static func normalizedForComparison(_ items: [TodoItem]) -> [TodoItem] {
        items.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    private static func preferredRecord(_ lhs: TodoItem, _ rhs: TodoItem) -> TodoItem {
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
        }
        if lhs.isDeleted != rhs.isDeleted {
            return lhs.isDeleted ? lhs : rhs
        }
        if lhs.isCompleted != rhs.isCompleted {
            return lhs.isCompleted ? lhs : rhs
        }
        return lhs.title >= rhs.title ? lhs : rhs
    }
}
