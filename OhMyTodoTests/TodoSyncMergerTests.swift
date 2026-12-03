import XCTest
@testable import OhMyTodo

final class TodoSyncMergerTests: XCTestCase {
    func testLegacyJSONDecodesWithFallbackUpdatedAtAndNilDeletedAt() throws {
        let json = """
        [
          {
            "id": "55EFD378-7FE2-4A60-9F1A-FA3F0E215B6B",
            "title": "旧版任务",
            "isCompleted": false,
            "createdAt": "2026-12-01T07:07:34Z"
          },
          {
            "id": "66EFD378-7FE2-4A60-9F1A-FA3F0E215B6C",
            "title": "旧版已完成",
            "isCompleted": true,
            "createdAt": "2026-12-01T07:07:34Z",
            "completedAt": "2026-12-01T08:00:00Z"
          }
        ]
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let items = try decoder.decode([TodoItem].self, from: json)

        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].updatedAt, items[0].createdAt)
        XCTAssertNil(items[0].deletedAt)
        XCTAssertEqual(items[1].updatedAt, items[1].completedAt)
        XCTAssertNil(items[1].deletedAt)
    }

    func testMergeCombinesDisjointLocalAndRemoteItems() {
        let now = Date()
        let localItem = TodoItem(title: "Mac A 任务", createdAt: now)
        let remoteItem = TodoItem(title: "Mac B 任务", createdAt: now)

        let merged = TodoSyncMerger.merge(local: [localItem], remote: [remoteItem], now: now)
        XCTAssertEqual(Set(merged.map(\.id)), Set([localItem.id, remoteItem.id]))
    }

    func testMergeUsesNewerUpdatedAtOnConcurrentEdits() {
        let id = UUID()
        let t1 = Date(timeIntervalSince1970: 1_796_100_000)
        let t2 = Date(timeIntervalSince1970: 1_796_100_500)

        let olderLocal = TodoItem(id: id, title: "旧标题", createdAt: t1, updatedAt: t1)
        let newerRemote = TodoItem(id: id, title: "新标题", isCompleted: true, createdAt: t1, completedAt: t2, updatedAt: t2)

        let merged = TodoSyncMerger.merge(local: [olderLocal], remote: [newerRemote], now: t2)
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].title, "新标题")
        XCTAssertTrue(merged[0].isCompleted)
    }

    func testMergePreservesNewerTombstoneAndAllowsNewerUndoRestore() {
        let id = UUID()
        let t1 = Date(timeIntervalSince1970: 1_796_100_000)
        let t2 = Date(timeIntervalSince1970: 1_796_100_100)
        let t3 = Date(timeIntervalSince1970: 1_796_100_200)

        let activeOlder = TodoItem(id: id, title: "任务", createdAt: t1, updatedAt: t1)
        let deletedNewer = TodoItem(id: id, title: "任务", createdAt: t1, updatedAt: t2, deletedAt: t2)

        let mergedDeleted = TodoSyncMerger.merge(local: [deletedNewer], remote: [activeOlder], now: t2)
        XCTAssertEqual(mergedDeleted.count, 1)
        XCTAssertTrue(mergedDeleted[0].isDeleted)

        let restoredNewest = TodoItem(id: id, title: "任务", createdAt: t1, updatedAt: t3, deletedAt: nil)
        let mergedRestored = TodoSyncMerger.merge(local: [deletedNewer], remote: [restoredNewest], now: t3)
        XCTAssertEqual(mergedRestored.count, 1)
        XCTAssertFalse(mergedRestored[0].isDeleted)
    }

    func testMergePrunesTombstonesOlderThanRetentionWindow() {
        let now = Date(timeIntervalSince1970: 1_796_100_000)
        let expiredTime = now.addingTimeInterval(-31 * 86_400)
        let recentTime = now.addingTimeInterval(-2 * 86_400)

        let expiredTombstone = TodoItem(title: "过期删除", createdAt: expiredTime, updatedAt: expiredTime, deletedAt: expiredTime)
        let recentTombstone = TodoItem(title: "近期删除", createdAt: recentTime, updatedAt: recentTime, deletedAt: recentTime)

        let merged = TodoSyncMerger.merge(local: [expiredTombstone, recentTombstone], remote: [], now: now, tombstoneRetentionDays: 30)
        XCTAssertEqual(merged.map(\.id), [recentTombstone.id])
    }

    func testMergeSnapshotMergesDisjointGroupsLWWUpdatesAndClearsDeletedGroupReferences() {
        let t1 = Date(timeIntervalSince1970: 1_796_100_000)
        let t2 = Date(timeIntervalSince1970: 1_796_100_200)
        let t3 = Date(timeIntervalSince1970: 1_796_100_400)

        let workID = UUID()
        let lifeID = UUID()
        let tempID = UUID()

        let localWork = TodoGroup(id: workID, name: "工作", color: .blue, sortOrder: 0, createdAt: t1, updatedAt: t1)
        let remoteWorkRenamed = TodoGroup(id: workID, name: "研发工作", color: .indigo, sortOrder: 0, createdAt: t1, updatedAt: t2)
        let remoteLife = TodoGroup(id: lifeID, name: "生活", color: .green, sortOrder: 1, createdAt: t1, updatedAt: t1)

        let localTemp = TodoGroup(id: tempID, name: "临时", color: .orange, sortOrder: 2, createdAt: t1, updatedAt: t1)
        let remoteTempDeleted = TodoGroup(id: tempID, name: "临时", color: .orange, sortOrder: 2, createdAt: t1, updatedAt: t3, deletedAt: t3)

        let itemInWork = TodoItem(title: "写周报", groupID: workID, createdAt: t1, updatedAt: t1)
        let itemInDeletedTemp = TodoItem(title: "保留但清掉分组", groupID: tempID, createdAt: t1, updatedAt: t1)

        let merged = TodoSyncMerger.mergeSnapshot(
            local: TodoDataSnapshot(items: [itemInWork, itemInDeletedTemp], groups: [localWork, localTemp]),
            remote: TodoDataSnapshot(items: [], groups: [remoteWorkRenamed, remoteLife, remoteTempDeleted]),
            now: t3
        )

        let mergedWork = merged.groups.first { $0.id == workID }
        XCTAssertEqual(mergedWork?.name, "研发工作")
        XCTAssertEqual(mergedWork?.color, .indigo)
        XCTAssertTrue(merged.groups.contains(where: { $0.id == lifeID && !$0.isDeleted }))
        XCTAssertTrue(merged.groups.first { $0.id == tempID }?.isDeleted == true)

        XCTAssertEqual(merged.items.first { $0.id == itemInWork.id }?.groupID, workID)
        XCTAssertNil(merged.items.first { $0.id == itemInDeletedTemp.id }?.groupID)
    }
}
