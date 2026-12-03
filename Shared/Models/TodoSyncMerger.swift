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

    /// Merges local and remote group records using last-writer-wins by `updatedAt`,
    /// preserving deletion tombstones and pruning expired tombstones.
    static func mergeGroups(
        local: [TodoGroup],
        remote: [TodoGroup],
        now: Date = Date(),
        tombstoneRetentionDays: Int = 30
    ) -> [TodoGroup] {
        var mergedByID: [UUID: TodoGroup] = [:]

        for group in local {
            if let existing = mergedByID[group.id] {
                mergedByID[group.id] = preferredGroup(existing, group)
            } else {
                mergedByID[group.id] = group
            }
        }

        for group in remote {
            if let existing = mergedByID[group.id] {
                mergedByID[group.id] = preferredGroup(existing, group)
            } else {
                mergedByID[group.id] = group
            }
        }

        let retentionInterval = TimeInterval(max(0, tombstoneRetentionDays) * 86_400)
        let cutoff = now.addingTimeInterval(-retentionInterval)

        let pruned = mergedByID.values.filter { group in
            if let deletedAt = group.deletedAt {
                return deletedAt >= cutoff
            }
            return true
        }

        return normalizedGroupsForComparison(Array(pruned))
    }

    /// Deterministically orders group records by UUID string for equality comparison.
    static func normalizedGroupsForComparison(_ groups: [TodoGroup]) -> [TodoGroup] {
        groups.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// Deterministically orders both items and groups in a snapshot for equality comparison.
    static func normalizedSnapshotForComparison(_ snapshot: TodoDataSnapshot) -> TodoDataSnapshot {
        TodoDataSnapshot(
            version: snapshot.version,
            items: normalizedForComparison(snapshot.items),
            groups: normalizedGroupsForComparison(snapshot.groups)
        )
    }

    /// Quantizes a `Date` to integer milliseconds matching JSON ISO-8601 persistence precision.
    static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }

    /// Quantizes an optional `Date` to integer milliseconds.
    static func milliseconds(_ date: Date?) -> Int64? {
        date.map(milliseconds)
    }

    /// Compares two item collections deterministically with millisecond timestamp precision.
    static func itemsEquivalent(_ lhs: [TodoItem], _ rhs: [TodoItem]) -> Bool {
        let normL = normalizedForComparison(lhs)
        let normR = normalizedForComparison(rhs)
        guard normL.count == normR.count else { return false }
        for (a, b) in zip(normL, normR) {
            guard a.id == b.id,
                  a.title == b.title,
                  a.isCompleted == b.isCompleted,
                  a.groupID == b.groupID,
                  milliseconds(a.reminderDate) == milliseconds(b.reminderDate),
                  milliseconds(a.createdAt) == milliseconds(b.createdAt),
                  milliseconds(a.completedAt) == milliseconds(b.completedAt),
                  milliseconds(a.updatedAt) == milliseconds(b.updatedAt),
                  milliseconds(a.deletedAt) == milliseconds(b.deletedAt)
            else {
                return false
            }
        }
        return true
    }

    /// Compares two group collections deterministically with millisecond timestamp precision.
    static func groupsEquivalent(_ lhs: [TodoGroup], _ rhs: [TodoGroup]) -> Bool {
        let normL = normalizedGroupsForComparison(lhs)
        let normR = normalizedGroupsForComparison(rhs)
        guard normL.count == normR.count else { return false }
        for (a, b) in zip(normL, normR) {
            guard a.id == b.id,
                  a.name == b.name,
                  a.color == b.color,
                  a.sortOrder == b.sortOrder,
                  milliseconds(a.createdAt) == milliseconds(b.createdAt),
                  milliseconds(a.updatedAt) == milliseconds(b.updatedAt),
                  milliseconds(a.deletedAt) == milliseconds(b.deletedAt)
            else {
                return false
            }
        }
        return true
    }

    /// Compares two snapshots for semantic equivalence at millisecond timestamp precision.
    static func snapshotsEquivalent(_ lhs: TodoDataSnapshot, _ rhs: TodoDataSnapshot) -> Bool {
        itemsEquivalent(lhs.items, rhs.items) && groupsEquivalent(lhs.groups, rhs.groups)
    }

    /// Merges local and remote snapshots and clears dangling `groupID` references to deleted groups.
    static func mergeSnapshot(
        local: TodoDataSnapshot,
        remote: TodoDataSnapshot,
        now: Date = Date(),
        tombstoneRetentionDays: Int = 30
    ) -> TodoDataSnapshot {
        let mergedGroups = mergeGroups(
            local: local.groups,
            remote: remote.groups,
            now: now,
            tombstoneRetentionDays: tombstoneRetentionDays
        )
        let deletedGroupIDs = Set(mergedGroups.filter(\.isDeleted).map(\.id))

        var mergedItems = merge(
            local: local.items,
            remote: remote.items,
            now: now,
            tombstoneRetentionDays: tombstoneRetentionDays
        )

        if !deletedGroupIDs.isEmpty {
            for index in mergedItems.indices {
                if let groupID = mergedItems[index].groupID, deletedGroupIDs.contains(groupID) {
                    mergedItems[index].groupID = nil
                }
            }
        }

        return TodoDataSnapshot(
            version: max(2, max(local.version, remote.version)),
            items: mergedItems,
            groups: mergedGroups
        )
    }

    private static func preferredRecord(_ lhs: TodoItem, _ rhs: TodoItem) -> TodoItem {
        let lhsMs = milliseconds(lhs.updatedAt)
        let rhsMs = milliseconds(rhs.updatedAt)
        if lhsMs != rhsMs {
            return lhsMs > rhsMs ? lhs : rhs
        }
        if lhs.isDeleted != rhs.isDeleted {
            return lhs.isDeleted ? lhs : rhs
        }
        if lhs.isCompleted != rhs.isCompleted {
            return lhs.isCompleted ? lhs : rhs
        }
        return lhs.title >= rhs.title ? lhs : rhs
    }

    private static func preferredGroup(_ lhs: TodoGroup, _ rhs: TodoGroup) -> TodoGroup {
        let lhsMs = milliseconds(lhs.updatedAt)
        let rhsMs = milliseconds(rhs.updatedAt)
        if lhsMs != rhsMs {
            return lhsMs > rhsMs ? lhs : rhs
        }
        if lhs.isDeleted != rhs.isDeleted {
            return lhs.isDeleted ? lhs : rhs
        }
        if lhs.sortOrder != rhs.sortOrder {
            return lhs.sortOrder < rhs.sortOrder ? lhs : rhs
        }
        return lhs.name >= rhs.name ? lhs : rhs
    }
}
