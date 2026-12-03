import XCTest
@testable import OhMyTodo

@MainActor
private final class SyncTestNotificationService: NotificationServiceProtocol, @unchecked Sendable {
    var canceledIDs: [UUID] = []
    var syncedBatches: [[UUID]] = []

    func configureCategories() {}
    func requestAuthorization() async -> NotificationAuthStatus { .authorized }
    func currentAuthorizationStatus() async -> NotificationAuthStatus { .authorized }
    func schedule(for item: TodoItem) {}

    func cancel(for id: UUID) {
        canceledIDs.append(id)
    }

    func syncAll(items: [TodoItem]) {
        syncedBatches.append(items.map(\.id))
    }

    func sendTestNotification(delaySeconds: TimeInterval) async -> NotificationTestResult {
        .scheduled
    }
}

@MainActor
private final class SyncTestDockBadgeService: DockBadgeServiceProtocol, @unchecked Sendable {
    var latestCount: Int = 0

    func updateBadge(count: Int) {
        latestCount = count
    }
}

private final class GatedCloudSyncService: CloudSyncServiceProtocol, @unchecked Sendable {
    var isAvailable: Bool { true }
    var syncDirectoryURL: URL? { nil }
    var syncFileURL: URL? { nil }

    @MainActor var remoteRecords: [TodoItem]? = []
    @MainActor var writeCount: Int = 0
    @MainActor private var gateOnFirstWrite = true
    @MainActor private var firstWriteStarted = false
    @MainActor private var firstWriteReleased = false
    @MainActor private var firstWriteStartedContinuation: CheckedContinuation<Void, Never>?
    @MainActor private var releaseFirstWriteContinuation: CheckedContinuation<Void, Never>?

    func readRemoteRecords() async throws -> [TodoItem]? {
        await MainActor.run { remoteRecords }
    }

    func writeRemoteRecords(_ records: [TodoItem]) async throws {
        let shouldGate = await MainActor.run { () -> Bool in
            writeCount += 1
            if gateOnFirstWrite {
                gateOnFirstWrite = false
                firstWriteStarted = true
                firstWriteStartedContinuation?.resume()
                firstWriteStartedContinuation = nil
                return true
            }
            return false
        }
        if shouldGate {
            await withCheckedContinuation { continuation in
                Task { @MainActor in
                    if self.firstWriteReleased {
                        continuation.resume()
                    } else {
                        self.releaseFirstWriteContinuation = continuation
                    }
                }
            }
        }
        await MainActor.run {
            remoteRecords = records
        }
    }

    @MainActor
    func waitForFirstWriteToStart() async {
        if firstWriteStarted { return }
        await withCheckedContinuation { continuation in
            firstWriteStartedContinuation = continuation
        }
    }

    @MainActor
    func releaseFirstWrite() {
        firstWriteReleased = true
        releaseFirstWriteContinuation?.resume()
        releaseFirstWriteContinuation = nil
    }

    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void) {}
    @MainActor func stopMonitoring() {}
}

@MainActor
final class TodoStoreSyncTests: XCTestCase {
    private var rootDir: URL!
    private var cloudRootDir: URL!
    private var defaultsAName: String!
    private var defaultsBName: String!
    private var storeA: TodoStore!
    private var storeB: TodoStore!
    private var badgeB: SyncTestDockBadgeService!
    private var notificationsB: SyncTestNotificationService!

    override func setUp() async throws {
        rootDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("OhMyTodoStoreSyncTests-\(UUID().uuidString)", isDirectory: true)
        cloudRootDir = rootDir.appendingPathComponent("CloudDocs", isDirectory: true)
        try FileManager.default.createDirectory(at: cloudRootDir, withIntermediateDirectories: true)

        defaultsAName = "com.ohmytodo.syncA.\(UUID().uuidString)"
        defaultsBName = "com.ohmytodo.syncB.\(UUID().uuidString)"

        let persistenceA = JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("macA/todos.json"))
        let persistenceB = JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("macB/todos.json"))

        badgeB = SyncTestDockBadgeService()
        notificationsB = SyncTestNotificationService()

        storeA = TodoStore(
            persistence: persistenceA,
            notificationService: SyncTestNotificationService(),
            dockBadgeService: SyncTestDockBadgeService(),
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: cloudRootDir),
            userDefaults: UserDefaults(suiteName: defaultsAName)!,
            autoStart: false
        )

        storeB = TodoStore(
            persistence: persistenceB,
            notificationService: notificationsB,
            dockBadgeService: badgeB,
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: cloudRootDir),
            userDefaults: UserDefaults(suiteName: defaultsBName)!,
            autoStart: false
        )
    }

    override func tearDown() async throws {
        await storeA?.setICloudSyncEnabled(false)
        await storeB?.setICloudSyncEnabled(false)
        if let defaultsAName {
            UserDefaults.standard.removePersistentDomain(forName: defaultsAName)
        }
        if let defaultsBName {
            UserDefaults.standard.removePersistentDomain(forName: defaultsBName)
        }
        if let rootDir {
            try? FileManager.default.removeItem(at: rootDir)
        }
    }

    func testTwoMacsMergeTasksAndSyncDeletionsAndBadge() async {
        let todayLater = Date().addingTimeInterval(1800)
        let itemA = storeA.addTodo(title: "Mac A 提醒任务", reminderDate: todayLater)!
        let itemB = storeB.addTodo(title: "Mac B 普通任务", reminderDate: nil)!

        let okA = await storeA.setICloudSyncEnabled(true)
        XCTAssertTrue(okA)

        let okB = await storeB.setICloudSyncEnabled(true)
        XCTAssertTrue(okB)

        // Both stores should now have both tasks, and storeB should reflect itemA in Dock badge & notifications
        XCTAssertEqual(Set(storeB.items.map(\.id)), Set([itemA.id, itemB.id]))
        XCTAssertEqual(storeB.badgeCount, 1)
        XCTAssertEqual(badgeB.latestCount, 1)
        XCTAssertTrue(notificationsB.syncedBatches.last?.contains(itemA.id) == true)

        // Delete dated task on Mac A and push
        storeA.deleteTodo(id: itemA.id)
        await storeA.syncWithCloudNow()

        // Sync Mac B -> deletion should propagate without resurrecting itemA, and badge should drop to 0
        await storeB.syncWithCloudNow()
        XCTAssertEqual(storeB.items.map(\.id), [itemB.id])
        XCTAssertEqual(storeB.badgeCount, 0)
        XCTAssertEqual(badgeB.latestCount, 0)

        // Disabling sync preserves local items cleanly
        _ = await storeB.setICloudSyncEnabled(false)
        XCTAssertEqual(storeB.syncState, .disabled)
        XCTAssertEqual(storeB.items.map(\.id), [itemB.id])
    }

    func testPlaceholderURLMatchesICloudEvictedConvention() {
        let fileURL = URL(fileURLWithPath: "/tmp/CloudDocs/OhMyTodo/todos.json")
        let placeholder = ICloudDriveSyncService.placeholderURL(for: fileURL)
        XCTAssertEqual(placeholder.path, "/tmp/CloudDocs/OhMyTodo/.todos.json.icloud")
    }

    func testLocalMutationDuringInFlightSyncTriggersFollowUpPush() async {
        let gatedCloud = GatedCloudSyncService()
        let suiteName = "com.ohmytodo.gated.\(UUID().uuidString)"
        let gatedStore = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("gated/todos.json")),
            notificationService: SyncTestNotificationService(),
            dockBadgeService: SyncTestDockBadgeService(),
            cloudSyncService: gatedCloud,
            userDefaults: UserDefaults(suiteName: suiteName)!,
            autoStart: false
        )
        defer {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let first = gatedStore.addTodo(title: "第一条", reminderDate: nil)!

        let syncTask = Task {
            _ = await gatedStore.setICloudSyncEnabled(true)
        }

        await gatedCloud.waitForFirstWriteToStart()

        // Mutate locally while first write is still in flight
        let second = gatedStore.addTodo(title: "同步途中新增", reminderDate: nil)!
        await gatedStore.syncWithCloudNow()

        gatedCloud.releaseFirstWrite()
        await syncTask.value

        XCTAssertGreaterThanOrEqual(gatedCloud.writeCount, 2)
        XCTAssertEqual(
            Set(gatedCloud.remoteRecords?.map(\.id) ?? []),
            Set([first.id, second.id])
        )
    }

    func testRepeatedSyncWithNoChangesDoesNotRewriteCloud() async {
        let spyCloud = SpySnapshotCloudSyncService(initialSnapshot: nil)
        let suiteName = "com.ohmytodo.spy.nowrite.\(UUID().uuidString)"
        let store = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("nowrite/todos.json")),
            notificationService: SyncTestNotificationService(),
            dockBadgeService: SyncTestDockBadgeService(),
            cloudSyncService: spyCloud,
            userDefaults: UserDefaults(suiteName: suiteName)!,
            autoStart: false
        )
        defer {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        // Sub-millisecond reminder date still compares cleanly after JSON round-trip
        let reminder = Date(timeIntervalSince1970: 1_796_200_000.4567)
        _ = store.addTodo(title: "不重复写入", reminderDate: reminder)

        let enabled = await store.setICloudSyncEnabled(true)
        XCTAssertTrue(enabled)
        XCTAssertEqual(spyCloud.writeCount, 1)

        await store.syncWithCloudNow()
        await store.syncWithCloudNow()
        XCTAssertEqual(spyCloud.writeCount, 1)
    }

    func testEmptyStoreEnablingSyncWhenRemoteMissingDoesNotWriteEmptySnapshot() async {
        let spyCloud = SpySnapshotCloudSyncService(initialSnapshot: nil)
        let suiteName = "com.ohmytodo.spy.empty.\(UUID().uuidString)"
        let store = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("empty/todos.json")),
            notificationService: SyncTestNotificationService(),
            dockBadgeService: SyncTestDockBadgeService(),
            cloudSyncService: spyCloud,
            userDefaults: UserDefaults(suiteName: suiteName)!,
            autoStart: false
        )
        defer {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let enabled = await store.setICloudSyncEnabled(true)
        XCTAssertTrue(enabled)
        XCTAssertEqual(spyCloud.writeCount, 0)
        XCTAssertNil(spyCloud.remoteSnapshot)
    }

    func testDisablingSyncMidReadIgnoresRemoteChangesAndKeepsDisabledState() async {
        let remoteOnlyItem = TodoItem(title: "远端任务")
        let gatedReadCloud = GatedReadCloudSyncService(
            remoteSnapshot: TodoDataSnapshot(version: 2, items: [remoteOnlyItem], groups: [])
        )
        let suiteName = "com.ohmytodo.gatedread.\(UUID().uuidString)"
        let store = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("gatedread/todos.json")),
            notificationService: SyncTestNotificationService(),
            dockBadgeService: SyncTestDockBadgeService(),
            cloudSyncService: gatedReadCloud,
            userDefaults: UserDefaults(suiteName: suiteName)!,
            autoStart: false
        )
        defer {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let enableTask = Task {
            await store.setICloudSyncEnabled(true)
        }
        await gatedReadCloud.waitForReadStart()

        _ = await store.setICloudSyncEnabled(false)
        gatedReadCloud.releaseRead()
        let result = await enableTask.value

        XCTAssertFalse(result)
        XCTAssertFalse(store.isICloudSyncEnabled)
        XCTAssertEqual(store.syncState, .disabled)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(gatedReadCloud.writeCount, 0)
    }

    func testSyncOrReconnectICloudRecoversAfterTransientUnavailability() async {
        let spyCloud = SpySnapshotCloudSyncService(initialSnapshot: nil)
        spyCloud.available = false
        let suiteName = "com.ohmytodo.reconnect.\(UUID().uuidString)"
        let store = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("reconnect/todos.json")),
            notificationService: SyncTestNotificationService(),
            dockBadgeService: SyncTestDockBadgeService(),
            cloudSyncService: spyCloud,
            userDefaults: UserDefaults(suiteName: suiteName)!,
            autoStart: false
        )
        defer {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        _ = store.addTodo(title: "重连测试", reminderDate: nil)
        let firstAttempt = await store.setICloudSyncEnabled(true)
        XCTAssertFalse(firstAttempt)
        if case .unavailable = store.syncState {} else {
            XCTFail("Expected unavailable state")
        }

        spyCloud.available = true
        let retried = await store.syncOrReconnectICloud()
        XCTAssertTrue(retried)
        XCTAssertTrue(store.isICloudSyncEnabled)
        XCTAssertEqual(spyCloud.writeCount, 1)
    }

    func testRapidDeleteAndUndoDoesNotResurrectDeletionOnSync() async {
        let okA = await storeA.setICloudSyncEnabled(true)
        let okB = await storeB.setICloudSyncEnabled(true)
        XCTAssertTrue(okA && okB)

        let task = storeA.addTodo(title: "秒删秒撤", reminderDate: nil)!
        await storeA.syncWithCloudNow()
        await storeB.syncWithCloudNow()
        XCTAssertEqual(storeB.items.map(\.id), [task.id])

        storeA.deleteTodo(id: task.id)
        storeA.undoLastDeletion()
        await storeA.syncWithCloudNow()
        await storeB.syncWithCloudNow()

        XCTAssertEqual(storeA.items.map(\.id), [task.id])
        XCTAssertEqual(storeB.items.map(\.id), [task.id])
    }
}

private final class SpySnapshotCloudSyncService: CloudSyncServiceProtocol, @unchecked Sendable {
    @MainActor var available: Bool = true
    var isAvailable: Bool { true }
    var syncDirectoryURL: URL? { nil }
    var syncFileURL: URL? { nil }

    @MainActor var remoteSnapshot: TodoDataSnapshot?
    @MainActor var writeCount: Int = 0

    init(initialSnapshot: TodoDataSnapshot?) {
        self._remoteSnapshot = initialSnapshot
    }

    @MainActor private var _remoteSnapshot: TodoDataSnapshot?

    func resolveAvailability() async -> Bool {
        await MainActor.run { available }
    }

    func readRemoteRecords() async throws -> [TodoItem]? {
        try await readRemoteSnapshot()?.items
    }

    func writeRemoteRecords(_ records: [TodoItem]) async throws {
        try await writeRemoteSnapshot(TodoDataSnapshot(version: 2, items: records, groups: []))
    }

    func readRemoteSnapshot() async throws -> TodoDataSnapshot? {
        await MainActor.run {
            let current = remoteSnapshot ?? _remoteSnapshot
            guard let current else { return nil }
            let data = try? JSONTodoPersistence.makeEncoder().encode(current)
            return data.flatMap { try? JSONTodoPersistence.decodeSnapshot(from: $0) }
        }
    }

    func writeRemoteSnapshot(_ snapshot: TodoDataSnapshot) async throws {
        let data = try JSONTodoPersistence.makeEncoder().encode(snapshot)
        let roundTripped = try JSONTodoPersistence.decodeSnapshot(from: data)
        await MainActor.run {
            writeCount += 1
            remoteSnapshot = roundTripped
            _remoteSnapshot = roundTripped
        }
    }

    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void) {}
    @MainActor func stopMonitoring() {}
}

private final class GatedReadCloudSyncService: CloudSyncServiceProtocol, @unchecked Sendable {
    var isAvailable: Bool { true }
    var syncDirectoryURL: URL? { nil }
    var syncFileURL: URL? { nil }

    @MainActor var writeCount: Int = 0
    @MainActor private let snapshot: TodoDataSnapshot?
    @MainActor private var readStarted = false
    @MainActor private var readReleased = false
    @MainActor private var readStartedContinuation: CheckedContinuation<Void, Never>?
    @MainActor private var releaseReadContinuation: CheckedContinuation<Void, Never>?

    init(remoteSnapshot: TodoDataSnapshot?) {
        self.snapshot = remoteSnapshot
    }

    func readRemoteRecords() async throws -> [TodoItem]? {
        try await readRemoteSnapshot()?.items
    }

    func writeRemoteRecords(_ records: [TodoItem]) async throws {
        try await writeRemoteSnapshot(TodoDataSnapshot(version: 2, items: records, groups: []))
    }

    func readRemoteSnapshot() async throws -> TodoDataSnapshot? {
        await MainActor.run {
            readStarted = true
            readStartedContinuation?.resume()
            readStartedContinuation = nil
        }
        await withCheckedContinuation { continuation in
            Task { @MainActor in
                if self.readReleased {
                    continuation.resume()
                } else {
                    self.releaseReadContinuation = continuation
                }
            }
        }
        return await MainActor.run { snapshot }
    }

    func writeRemoteSnapshot(_ snapshot: TodoDataSnapshot) async throws {
        await MainActor.run { writeCount += 1 }
    }

    @MainActor
    func waitForReadStart() async {
        if readStarted { return }
        await withCheckedContinuation { continuation in
            readStartedContinuation = continuation
        }
    }

    @MainActor
    func releaseRead() {
        readReleased = true
        releaseReadContinuation?.resume()
        releaseReadContinuation = nil
    }

    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void) {}
    @MainActor func stopMonitoring() {}
}
