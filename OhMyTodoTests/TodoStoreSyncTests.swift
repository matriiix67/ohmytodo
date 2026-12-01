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
}
