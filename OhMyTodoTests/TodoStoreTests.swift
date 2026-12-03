import UniformTypeIdentifiers
import XCTest
@testable import OhMyTodo

@MainActor
private final class MockNotificationService: NotificationServiceProtocol, @unchecked Sendable {
    var scheduledIDs: [UUID] = []
    var canceledIDs: [UUID] = []
    var syncedItemIDs: [[UUID]] = []
    var authRequestCount = 0
    var statusToReturn: NotificationAuthStatus = .authorized
    var testResultToReturn: NotificationTestResult = .scheduled

    func configureCategories() {}

    func requestAuthorization() async -> NotificationAuthStatus {
        authRequestCount += 1
        return statusToReturn
    }

    func currentAuthorizationStatus() async -> NotificationAuthStatus {
        statusToReturn
    }

    func schedule(for item: TodoItem) {
        scheduledIDs.append(item.id)
    }

    func cancel(for id: UUID) {
        canceledIDs.append(id)
    }

    func syncAll(items: [TodoItem]) {
        syncedItemIDs.append(items.map(\.id))
    }

    func sendTestNotification(delaySeconds: TimeInterval) async -> NotificationTestResult {
        testResultToReturn
    }
}

@MainActor
private final class MockDockBadgeService: DockBadgeServiceProtocol, @unchecked Sendable {
    var recordedCounts: [Int] = []

    var latestCount: Int? {
        recordedCounts.last
    }

    func updateBadge(count: Int) {
        recordedCounts.append(count)
    }
}

private final class TestNoOpCloudSyncService: CloudSyncServiceProtocol, @unchecked Sendable {
    var isAvailable: Bool { false }
    var syncDirectoryURL: URL? { nil }
    var syncFileURL: URL? { nil }
    func readRemoteRecords() async throws -> [TodoItem]? { nil }
    func writeRemoteRecords(_ records: [TodoItem]) async throws {}
    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void) {}
    @MainActor func stopMonitoring() {}
}

@MainActor
final class TodoStoreTests: XCTestCase {
    private var tempDir: URL!
    private var defaultsSuiteName: String!
    private var defaults: UserDefaults!
    private var notifications: MockNotificationService!
    private var dockBadge: MockDockBadgeService!
    private var store: TodoStore!

    override func setUp() async throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("OhMyTodoStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        defaultsSuiteName = "com.ohmytodo.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)!
        notifications = MockNotificationService()
        dockBadge = MockDockBadgeService()

        let persistence = JSONTodoPersistence(fileURL: tempDir.appendingPathComponent("todos.json"))
        store = TodoStore(
            persistence: persistence,
            notificationService: notifications,
            dockBadgeService: dockBadge,
            cloudSyncService: TestNoOpCloudSyncService(),
            userDefaults: defaults,
            autoStart: false
        )
    }

    override func tearDown() async throws {
        if let defaultsSuiteName {
            UserDefaults.standard.removePersistentDomain(forName: defaultsSuiteName)
        }
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testAddingUndatedTodoDoesNotIncrementBadgeOrScheduleNotification() {
        let added = store.addTodo(title: "  买咖啡豆  ", reminderDate: nil)
        XCTAssertNotNil(added)
        XCTAssertEqual(added?.title, "买咖啡豆")
        XCTAssertEqual(store.badgeCount, 0)
        XCTAssertEqual(dockBadge.latestCount, 0)
        XCTAssertTrue(notifications.scheduledIDs.isEmpty)
    }

    func testAddingBlankTodoIsIgnored() {
        let added = store.addTodo(title: "   \n  ", reminderDate: nil)
        XCTAssertNil(added)
        XCTAssertTrue(store.items.isEmpty)
    }

    func testAddingTodayDatedTodoIncrementsBadgeAndSchedulesNotification() {
        let todayLater = Date().addingTimeInterval(300)
        let added = store.addTodo(title: "提交周报", reminderDate: todayLater)!

        XCTAssertEqual(store.badgeCount, 1)
        XCTAssertEqual(dockBadge.latestCount, 1)
        XCTAssertEqual(notifications.scheduledIDs, [added.id])
    }

    func testFutureDatedTodoRespectsBadgeModeSwitch() {
        let nextWeek = Date().addingTimeInterval(7 * 86400)
        let added = store.addTodo(title: "下周体检", reminderDate: nextWeek)!

        XCTAssertEqual(notifications.scheduledIDs, [added.id])
        XCTAssertEqual(store.badgeMode, .todayAndOverdue)
        XCTAssertEqual(store.badgeCount, 0)
        XCTAssertEqual(dockBadge.latestCount, 0)

        store.toggleBadgeMode()
        XCTAssertEqual(store.badgeMode, .allDated)
        XCTAssertEqual(store.badgeCount, 1)
        XCTAssertEqual(dockBadge.latestCount, 1)
    }

    func testCompletingDeletingAndClearingDateCancelNotificationAndDecrementBadge() {
        let todayLater = Date().addingTimeInterval(600)
        let item1 = store.addTodo(title: "任务一", reminderDate: todayLater)!
        let item2 = store.addTodo(title: "任务二", reminderDate: todayLater)!
        let item3 = store.addTodo(title: "任务三", reminderDate: todayLater)!
        XCTAssertEqual(store.badgeCount, 3)

        // Complete item1
        store.toggleCompletion(id: item1.id)
        XCTAssertEqual(store.badgeCount, 2)
        XCTAssertTrue(notifications.canceledIDs.contains(item1.id))

        // Clear date on item2
        store.updateReminder(id: item2.id, date: nil)
        XCTAssertEqual(store.badgeCount, 1)
        XCTAssertTrue(notifications.canceledIDs.contains(item2.id))

        // Delete item3
        store.deleteTodo(id: item3.id)
        XCTAssertEqual(store.badgeCount, 0)
        XCTAssertEqual(dockBadge.latestCount, 0)
        XCTAssertTrue(notifications.canceledIDs.contains(item3.id))
    }

    func testSnoozeOverdueTodoReschedulesToFuture() {
        let past = Date().addingTimeInterval(-3600)
        let item = store.addTodo(title: "逾期任务", reminderDate: past)!
        notifications.scheduledIDs.removeAll()

        let before = Date()
        store.snooze(id: item.id, minutes: 10)
        let updated = store.items.first(where: { $0.id == item.id })!

        XCTAssertFalse(updated.isCompleted)
        XCTAssertNotNil(updated.reminderDate)
        XCTAssertGreaterThan(updated.reminderDate!, before.addingTimeInterval(9 * 60))
        XCTAssertEqual(notifications.scheduledIDs, [item.id])
    }

    func testClearCompletedRemovesOnlyCompletedItems() {
        let active = store.addTodo(title: "保留项", reminderDate: nil)!
        let done = store.addTodo(title: "已完成项", reminderDate: nil)!
        store.markCompleted(id: done.id)

        store.clearCompleted()

        XCTAssertEqual(store.items.map(\.id), [active.id])
        XCTAssertEqual(store.completedCount, 0)
    }

    func testUndoAfterDeletingDatedTodoRestoresItemNotificationAndBadge() {
        let todayLater = Date().addingTimeInterval(600)
        let item = store.addTodo(title: "重要会议", reminderDate: todayLater)!
        notifications.scheduledIDs.removeAll()

        store.deleteTodo(id: item.id)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(store.badgeCount, 0)
        XCTAssertEqual(store.undoBannerMessage, "已删除「重要会议」")

        store.undoLastDeletion()
        XCTAssertEqual(store.items.map(\.id), [item.id])
        XCTAssertEqual(store.badgeCount, 1)
        XCTAssertEqual(dockBadge.latestCount, 1)
        XCTAssertEqual(notifications.scheduledIDs, [item.id])
        XCTAssertNil(store.undoBannerMessage)
    }

    func testUndoAfterClearCompletedRestoresCompletedItems() {
        let active = store.addTodo(title: "进行中", reminderDate: nil)!
        let done1 = store.addTodo(title: "已完成1", reminderDate: nil)!
        let done2 = store.addTodo(title: "已完成2", reminderDate: nil)!
        store.markCompleted(id: done1.id)
        store.markCompleted(id: done2.id)

        store.clearCompleted()
        XCTAssertEqual(store.items.map(\.id), [active.id])
        XCTAssertEqual(store.undoBannerMessage, "已清理 2 项已完成待办")

        store.undoLastDeletion()
        XCTAssertEqual(store.items.count, 3)
        XCTAssertEqual(store.completedCount, 2)
        XCTAssertNil(store.undoBannerMessage)
    }

    func testFirstDatedTodoResyncsAfterAuthorizationGranted() async {
        notifications.statusToReturn = .authorized
        XCTAssertEqual(store.notificationAuthStatus, .notDetermined)

        let future = Date().addingTimeInterval(1800)
        let added = store.addTodo(title: "首条提醒", reminderDate: future)!

        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(store.notificationAuthStatus, .authorized)
        XCTAssertEqual(notifications.authRequestCount, 1)
        XCTAssertTrue(notifications.syncedItemIDs.contains([added.id]))
    }

    func testSendTestNotificationUpdatesAuthAndReturnsScheduled() async {
        notifications.statusToReturn = .authorized
        notifications.testResultToReturn = .scheduled

        let result = await store.sendTestNotification()
        XCTAssertEqual(result, .scheduled)
        XCTAssertEqual(store.notificationAuthStatus, .authorized)
    }

    func testGroupCRUDFilteringSectionsAndDeletePreservesTodos() {
        let work = store.addGroup(name: "工作", color: .blue)!
        let life = store.addGroup(name: "生活", color: .green)!
        XCTAssertEqual(store.groups.map(\.id), [work.id, life.id])

        store.updateGroup(id: work.id, name: "核心工作", color: .indigo)
        XCTAssertEqual(store.group(for: work.id)?.name, "核心工作")
        XCTAssertEqual(store.group(for: work.id)?.color, .indigo)

        let workTodo = store.addTodo(title: "上线评审", reminderDate: nil, groupID: work.id)!
        let lifeTodo = store.addTodo(title: "买水果", reminderDate: nil, groupID: life.id)!
        let ungroupedTodo = store.addTodo(title: "随手记", reminderDate: nil, groupID: nil)!

        store.activeGroupFilter = .group(work.id)
        XCTAssertEqual(store.filteredActiveItems().map(\.id), [workTodo.id])

        store.activeGroupFilter = .ungrouped
        XCTAssertEqual(store.filteredActiveItems().map(\.id), [ungroupedTodo.id])

        store.activeGroupFilter = .all
        let sections = store.groupedActiveSections(from: store.filteredActiveItems())
        XCTAssertEqual(sections.map(\.title), ["核心工作", "生活", "未分组"])
        XCTAssertEqual(sections[0].items.map(\.id), [workTodo.id])
        XCTAssertEqual(sections[1].items.map(\.id), [lifeTodo.id])
        XCTAssertEqual(sections[2].items.map(\.id), [ungroupedTodo.id])

        store.assignGroup(todoID: ungroupedTodo.id, groupID: life.id)
        XCTAssertEqual(store.activeCount(for: .group(life.id)), 2)

        store.activeGroupFilter = .group(work.id)
        store.deleteGroup(id: work.id)
        XCTAssertEqual(store.activeGroupFilter, .all)
        XCTAssertNil(store.group(for: work.id))
        XCTAssertEqual(store.items.count, 3)
        XCTAssertNil(store.items.first { $0.id == workTodo.id }?.groupID)
        XCTAssertEqual(store.activeCount(for: .ungrouped), 1)
    }

    func testAtomicUpdateTodoFilteredCompletedAndFilterResetOnAdd() {
        let work = store.addGroup(name: "工作", color: .blue)!
        let futureDate = Date().addingTimeInterval(3 * 86_400)
        let todayDate = Date().addingTimeInterval(1200)

        let item = store.addTodo(title: "原标题", reminderDate: todayDate)!
        store.updateTodo(id: item.id, title: "新标题", reminderDate: futureDate, groupID: work.id)

        let updated = store.items.first { $0.id == item.id }!
        XCTAssertEqual(updated.title, "新标题")
        XCTAssertEqual(updated.reminderDate, futureDate)
        XCTAssertEqual(updated.groupID, work.id)

        let undatedDone = store.addTodo(title: "无日期已完成", reminderDate: nil)!
        store.markCompleted(id: undatedDone.id)
        let futureDone = store.addTodo(title: "未来日期已完成", reminderDate: futureDate)!
        store.markCompleted(id: futureDone.id)

        store.activeFilter = .scheduled
        XCTAssertEqual(store.filteredCompletedItems().map(\.id), [futureDone.id])

        // Adding an undated todo while on .today resets blocking filter so the new item is visible
        store.activeFilter = .today
        let newUndated = store.addTodo(title: "随手记", reminderDate: nil)!
        XCTAssertEqual(store.activeFilter, .all)
        XCTAssertTrue(store.filteredActiveItems().contains(where: { $0.id == newUndated.id }))
    }

    func testRequestNotificationPermissionRefreshesBadgeAndSyncsSortedItems() async {
        let todayLater = Date().addingTimeInterval(1800)
        let item = store.addTodo(title: "带提醒", reminderDate: todayLater)!
        notifications.syncedItemIDs.removeAll()
        dockBadge.recordedCounts.removeAll()
        notifications.statusToReturn = .authorized

        await store.requestNotificationPermission()

        XCTAssertEqual(store.notificationAuthStatus, .authorized)
        XCTAssertEqual(notifications.syncedItemIDs.last, [item.id])
        XCTAssertEqual(dockBadge.latestCount, 1)
    }

    func testReorderGroupsPersistsOrderAndUpdatesGroupedSections() {
        let reorderURL = tempDir.appendingPathComponent("reorder-todos.json")
        let syncStore = TodoStore(
            persistence: JSONTodoPersistence(fileURL: reorderURL),
            notificationService: notifications,
            dockBadgeService: dockBadge,
            cloudSyncService: TestNoOpCloudSyncService(),
            userDefaults: defaults,
            autoStart: false,
            persistAsync: false
        )

        let growth = syncStore.addGroup(name: "增长", color: .teal)!
        let work = syncStore.addGroup(name: "工作", color: .blue)!
        let life = syncStore.addGroup(name: "生活", color: .green)!
        XCTAssertEqual(syncStore.groups.map(\.id), [growth.id, work.id, life.id])

        _ = syncStore.addTodo(title: "增长实验", reminderDate: nil, groupID: growth.id)
        _ = syncStore.addTodo(title: "代码评审", reminderDate: nil, groupID: work.id)
        _ = syncStore.addTodo(title: "买咖啡", reminderDate: nil, groupID: life.id)
        _ = syncStore.addTodo(title: "未分组事项", reminderDate: nil, groupID: nil)

        syncStore.moveGroup(id: life.id, to: growth.id)
        XCTAssertEqual(syncStore.groups.map(\.id), [life.id, growth.id, work.id])
        XCTAssertEqual(syncStore.groups.map(\.sortOrder), [0, 1, 2])

        syncStore.moveGroups(fromOffsets: IndexSet(integer: 2), toOffset: 1)
        XCTAssertEqual(syncStore.groups.map(\.id), [life.id, work.id, growth.id])

        syncStore.reorderGroups(orderedIDs: [work.id, life.id])
        XCTAssertEqual(syncStore.groups.map(\.id), [work.id, life.id, growth.id])
        XCTAssertEqual(syncStore.groups.map(\.sortOrder), [0, 1, 2])

        let sections = syncStore.groupedActiveSections(from: syncStore.filteredActiveItems())
        XCTAssertEqual(sections.map(\.title), ["工作", "生活", "增长", "未分组"])

        let reloadedStore = TodoStore(
            persistence: JSONTodoPersistence(fileURL: reorderURL),
            notificationService: notifications,
            dockBadgeService: dockBadge,
            cloudSyncService: TestNoOpCloudSyncService(),
            userDefaults: defaults,
            autoStart: false,
            persistAsync: false
        )
        XCTAssertEqual(reloadedStore.groups.map(\.id), [work.id, life.id, growth.id])
        XCTAssertEqual(reloadedStore.groups.map(\.sortOrder), [0, 1, 2])
    }

    func testDragPayloadRoundTripAndAssignGroupUpdatesCountsAndSections() {
        let todoUUID = UUID()
        let groupUUID = UUID()
        let encodedTodo = TodoDragPayload.todo(todoUUID)
        let encodedGroup = TodoDragPayload.group(groupUUID)

        XCTAssertEqual(TodoDragPayload.parseTodoID(from: encodedTodo), todoUUID)
        XCTAssertNil(TodoDragPayload.parseGroupID(from: encodedTodo))
        XCTAssertEqual(TodoDragPayload.parseGroupID(from: encodedGroup), groupUUID)
        XCTAssertNil(TodoDragPayload.parseTodoID(from: encodedGroup))
        XCTAssertNil(TodoDragPayload.parseTodoID(from: "plain-text"))
        XCTAssertNil(TodoDragPayload.parseGroupID(from: "plain-text"))

        XCTAssertFalse(UTType.ohMyTodoItem.conforms(to: .ohMyTodoGroup))
        XCTAssertFalse(UTType.ohMyTodoGroup.conforms(to: .ohMyTodoItem))
        let todoProvider = TodoDragPayload.todoItemProvider(for: todoUUID)
        let groupProvider = TodoDragPayload.groupItemProvider(for: groupUUID)
        XCTAssertTrue(todoProvider.hasItemConformingToTypeIdentifier(UTType.ohMyTodoItem.identifier))
        XCTAssertFalse(todoProvider.hasItemConformingToTypeIdentifier(UTType.ohMyTodoGroup.identifier))
        XCTAssertTrue(groupProvider.hasItemConformingToTypeIdentifier(UTType.ohMyTodoGroup.identifier))
        XCTAssertFalse(groupProvider.hasItemConformingToTypeIdentifier(UTType.ohMyTodoItem.identifier))

        let growth = store.addGroup(name: "增长", color: .teal)!
        let work = store.addGroup(name: "工作", color: .blue)!

        let activeTodo = store.addTodo(title: "跨分组待办", reminderDate: nil, groupID: growth.id)!
        let completedTodo = store.addTodo(title: "已完成待办", reminderDate: nil, groupID: growth.id)!
        store.markCompleted(id: completedTodo.id)

        XCTAssertEqual(store.activeCount(for: .group(growth.id)), 1)
        XCTAssertEqual(store.activeCount(for: .group(work.id)), 0)
        XCTAssertEqual(store.activeCount(for: .ungrouped), 0)

        // Move active todo from 增长 -> 工作
        store.assignGroup(todoID: activeTodo.id, groupID: work.id)
        XCTAssertEqual(store.activeCount(for: .group(growth.id)), 0)
        XCTAssertEqual(store.activeCount(for: .group(work.id)), 1)

        store.activeGroupFilter = .group(work.id)
        XCTAssertEqual(store.filteredActiveItems().map(\.id), [activeTodo.id])

        // Move active todo to 未分组 (nil)
        store.assignGroup(todoID: activeTodo.id, groupID: nil)
        XCTAssertEqual(store.activeCount(for: .group(work.id)), 0)
        XCTAssertEqual(store.activeCount(for: .ungrouped), 1)

        store.activeGroupFilter = .all
        let sections = store.groupedActiveSections(from: store.filteredActiveItems())
        XCTAssertEqual(sections.map(\.title), ["未分组"])
        XCTAssertEqual(sections[0].items.map(\.id), [activeTodo.id])

        // Moving a completed todo preserves completion while updating its group assignment
        store.assignGroup(todoID: completedTodo.id, groupID: work.id)
        let movedCompleted = store.items.first { $0.id == completedTodo.id }
        XCTAssertEqual(movedCompleted?.groupID, work.id)
        XCTAssertTrue(movedCompleted?.isCompleted == true)
    }
}
