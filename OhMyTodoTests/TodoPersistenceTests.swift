import XCTest
@testable import OhMyTodo

final class TodoPersistenceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("OhMyTodoPersistenceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testLoadNonexistentFileReturnsEmpty() throws {
        let fileURL = tempDir.appendingPathComponent("missing.json")
        let persistence = JSONTodoPersistence(fileURL: fileURL)
        let loaded = try persistence.load()
        XCTAssertTrue(loaded.isEmpty)
    }

    func testSaveAndReloadRoundTripPreservesFields() throws {
        let fileURL = tempDir.appendingPathComponent("nested/todos.json")
        let persistence = JSONTodoPersistence(fileURL: fileURL)

        let item1 = TodoItem(
            id: UUID(),
            title: "交房租",
            isCompleted: false,
            reminderDate: Date(timeIntervalSince1970: 1_796_123_400),
            createdAt: Date(timeIntervalSince1970: 1_796_100_000),
            completedAt: nil
        )
        let item2 = TodoItem(
            id: UUID(),
            title: "买牛奶",
            isCompleted: true,
            reminderDate: nil,
            createdAt: Date(timeIntervalSince1970: 1_796_100_100),
            completedAt: Date(timeIntervalSince1970: 1_796_101_000)
        )

        try persistence.save([item1, item2])
        let loaded = try persistence.load()
        XCTAssertEqual(loaded, [item1, item2])

        try persistence.save([item2])
        let overwritten = try persistence.load()
        XCTAssertEqual(overwritten, [item2])
    }

    func testCorruptJSONCreatesBackupBeforeThrowing() throws {
        let fileURL = tempDir.appendingPathComponent("todos.json")
        let corruptData = Data("{ not valid json".utf8)
        try corruptData.write(to: fileURL)

        let persistence = JSONTodoPersistence(fileURL: fileURL)
        XCTAssertThrowsError(try persistence.load())

        let files = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
        let backups = files.filter { $0.hasPrefix("todos.corrupt.") && $0.hasSuffix(".json") }
        XCTAssertEqual(backups.count, 1)

        let backupContent = try Data(contentsOf: tempDir.appendingPathComponent(backups[0]))
        XCTAssertEqual(backupContent, corruptData)
    }

    func testLegacyV1ArrayDecodesAsSnapshotAndV2SnapshotRoundTrips() throws {
        let legacyFileURL = tempDir.appendingPathComponent("legacy_todos.json")
        let legacyJSON = """
        [
          {
            "id": "55EFD378-7FE2-4A60-9F1A-FA3F0E215B6B",
            "title": "旧版待办",
            "isCompleted": false,
            "createdAt": "2026-12-01T07:07:34Z"
          }
        ]
        """.data(using: .utf8)!
        try legacyJSON.write(to: legacyFileURL)

        let legacyPersistence = JSONTodoPersistence(fileURL: legacyFileURL)
        let loadedLegacy = try legacyPersistence.loadSnapshot()
        XCTAssertEqual(loadedLegacy.items.count, 1)
        XCTAssertEqual(loadedLegacy.items[0].title, "旧版待办")
        XCTAssertNil(loadedLegacy.items[0].groupID)
        XCTAssertTrue(loadedLegacy.groups.isEmpty)

        let v2FileURL = tempDir.appendingPathComponent("v2_todos.json")
        let workGroup = TodoGroup(name: "工作", color: .indigo, sortOrder: 0, createdAt: Date(timeIntervalSince1970: 1_796_100_000))
        let groupedItem = TodoItem(
            title: "发版检查",
            isCompleted: false,
            reminderDate: nil,
            groupID: workGroup.id,
            createdAt: Date(timeIntervalSince1970: 1_796_100_100)
        )
        let snapshot = TodoDataSnapshot(version: 2, items: [groupedItem], groups: [workGroup])

        let v2Persistence = JSONTodoPersistence(fileURL: v2FileURL)
        try v2Persistence.saveSnapshot(snapshot)
        let reloaded = try v2Persistence.loadSnapshot()
        XCTAssertEqual(reloaded.groups, [workGroup])
        XCTAssertEqual(reloaded.items, [groupedItem])
        XCTAssertEqual(reloaded.items[0].groupID, workGroup.id)
    }

    func testSubSecondMillisecondPrecisionSurvivesRoundTripAndEquivalenceCheck() throws {
        let fileURL = tempDir.appendingPathComponent("precision.json")
        let persistence = JSONTodoPersistence(fileURL: fileURL)

        let created = Date(timeIntervalSince1970: 1_796_100_000.25)
        let updated = Date(timeIntervalSince1970: 1_796_100_005.75)
        let item = TodoItem(title: "毫秒精度", createdAt: created, updatedAt: updated)
        let snapshot = TodoDataSnapshot(version: 2, items: [item], groups: [])

        try persistence.saveSnapshot(snapshot)
        let reloaded = try persistence.loadSnapshot()

        XCTAssertTrue(TodoSyncMerger.snapshotsEquivalent(snapshot, reloaded))

        let jittered = TodoItem(
            id: item.id,
            title: item.title,
            createdAt: Date(timeIntervalSince1970: 1_796_100_000.2500002),
            updatedAt: Date(timeIntervalSince1970: 1_796_100_005.7499998)
        )
        XCTAssertTrue(
            TodoSyncMerger.snapshotsEquivalent(
                snapshot,
                TodoDataSnapshot(version: 2, items: [jittered], groups: [])
            )
        )
    }

    @MainActor
    func testCompactEncoderAndStartupExpiredTombstonePruning() throws {
        let fileURL = tempDir.appendingPathComponent("pruned_todos.json")
        let persistence = JSONTodoPersistence(fileURL: fileURL)
        let now = Date()
        let liveItem = TodoItem(title: "保留待办", createdAt: now, updatedAt: now)
        let recentTombstone = TodoItem(
            title: "近期删除",
            createdAt: now.addingTimeInterval(-86_400 * 5),
            updatedAt: now.addingTimeInterval(-86_400 * 2),
            deletedAt: now.addingTimeInterval(-86_400 * 2)
        )
        let expiredTombstone = TodoItem(
            title: "45天前删除",
            createdAt: now.addingTimeInterval(-86_400 * 50),
            updatedAt: now.addingTimeInterval(-86_400 * 45),
            deletedAt: now.addingTimeInterval(-86_400 * 45)
        )
        let snapshot = TodoDataSnapshot(version: 2, items: [liveItem, recentTombstone, expiredTombstone], groups: [])

        let compactData = try JSONTodoPersistence.makeEncoder(prettyPrinted: false).encode(snapshot)
        let compactText = try XCTUnwrap(String(data: compactData, encoding: .utf8))
        XCTAssertFalse(compactText.contains("\n"))
        try compactData.write(to: fileURL)

        let suiteName = "com.ohmytodo.prune.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let store = TodoStore(
            persistence: persistence,
            notificationService: NoOpNotificationService(),
            dockBadgeService: NoOpDockBadgeService(),
            cloudSyncService: NoOpCloudSyncService(),
            userDefaults: UserDefaults(suiteName: suiteName)!,
            autoStart: false,
            persistAsync: false
        )
        XCTAssertEqual(store.items.map(\.id), [liveItem.id])

        let savedAfterStartup = try persistence.loadSnapshot()
        XCTAssertEqual(Set(savedAfterStartup.items.map(\.id)), Set([liveItem.id, recentTombstone.id]))
    }
}
