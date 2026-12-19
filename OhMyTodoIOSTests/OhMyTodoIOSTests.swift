import XCTest
@testable import OhMyTodoIOS

@MainActor
private final class IOSTestNotificationService: NotificationServiceProtocol, @unchecked Sendable {
    var scheduledIDs: [UUID] = []
    var canceledIDs: [UUID] = []

    func configureCategories() {}
    func requestAuthorization() async -> NotificationAuthStatus { .authorized }
    func currentAuthorizationStatus() async -> NotificationAuthStatus { .authorized }
    func schedule(for item: TodoItem) { scheduledIDs.append(item.id) }
    func cancel(for id: UUID) { canceledIDs.append(id) }
    func syncAll(items: [TodoItem]) {}
    func sendTestNotification(delaySeconds: TimeInterval) async -> NotificationTestResult { .scheduled }
}

@MainActor
private final class IOSTestBadgeService: AppBadgeServiceProtocol, @unchecked Sendable {
    var latestCount: Int = 0

    func updateBadge(count: Int) {
        latestCount = count
    }
}

@MainActor
final class OhMyTodoIOSTests: XCTestCase {
    private var rootDir: URL!
    private var suiteName: String!

    override func setUp() async throws {
        rootDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("OhMyTodoIOSTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
        suiteName = "com.ohmytodo.ios.tests.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        if let suiteName {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        if let rootDir {
            try? FileManager.default.removeItem(at: rootDir)
        }
    }

    func testEnglishOnIOSUsesLocalizedResourcesAndReminderTimes() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let settings = AppSettings(userDefaults: defaults, applySystemAppearance: false)
        settings.language = .english
        XCTAssertEqual(AppLanguage.saved(in: defaults).text("未分组"), "Ungrouped")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 12)))
        let parsed = try XCTUnwrap(SmartDateParser.parse("Send the draft tomorrow at 3 PM", now: now, calendar: calendar))
        XCTAssertEqual(parsed.cleanedTitle, "Send the draft")
        XCTAssertEqual(TodoSorter.formatReminderDate(parsed.reminderDate, now: now, calendar: calendar, language: settings.language), "Tomorrow 3:00 PM")
    }

    func testIOSTodoStoreAndSmartDateParserWorkEndToEnd() {
        let defaults = UserDefaults(suiteName: suiteName)!
        let badge = IOSTestBadgeService()
        let notifications = IOSTestNotificationService()
        let store = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("todos.json")),
            notificationService: notifications,
            dockBadgeService: badge,
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: rootDir.appendingPathComponent("Cloud")),
            userDefaults: defaults,
            autoStart: false
        )

        let todayNoon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let parsed = SmartDateParser.parse("1小时后 开会", now: todayNoon)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.cleanedTitle, "开会")

        let added = store.addTodo(title: parsed!.cleanedTitle, reminderDate: parsed!.reminderDate)
        XCTAssertNotNil(added)
        XCTAssertEqual(store.activeCount, 1)
        XCTAssertEqual(store.badgeCount, 1)
        XCTAssertEqual(badge.latestCount, 1)
        XCTAssertEqual(notifications.scheduledIDs, [added!.id])

        store.toggleCompletion(id: added!.id)
        XCTAssertEqual(store.activeCount, 0)
        XCTAssertEqual(store.completedCount, 1)
        XCTAssertEqual(badge.latestCount, 0)
    }

    func testIOSAppSettingsLoadsSystemFonts() {
        let defaults = UserDefaults(suiteName: suiteName)!
        let settings = AppSettings(userDefaults: defaults, applySystemAppearance: false)

        XCTAssertEqual(settings.appearanceMode, .system)
        XCTAssertEqual(settings.accentTheme, .blue)
        XCTAssertFalse(AppSettings.availableFontFamilies().isEmpty)
    }

    func testCrossDeviceICloudSyncMergesAndPropagatesDeletions() async throws {
        let cloudRoot = rootDir.appendingPathComponent("SharedICloud", isDirectory: true)
        try FileManager.default.createDirectory(at: cloudRoot, withIntermediateDirectories: true)

        let macDefaults = UserDefaults(suiteName: "\(suiteName!).mac")!
        let iosDefaults = UserDefaults(suiteName: "\(suiteName!).ios")!
        defer {
            UserDefaults.standard.removePersistentDomain(forName: "\(suiteName!).mac")
            UserDefaults.standard.removePersistentDomain(forName: "\(suiteName!).ios")
        }

        let macStore = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("mac/todos.json")),
            notificationService: IOSTestNotificationService(),
            dockBadgeService: IOSTestBadgeService(),
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: cloudRoot),
            userDefaults: macDefaults,
            autoStart: false
        )
        let iosBadge = IOSTestBadgeService()
        let iosStore = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("ios/todos.json")),
            notificationService: IOSTestNotificationService(),
            dockBadgeService: iosBadge,
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: cloudRoot),
            userDefaults: iosDefaults,
            autoStart: false
        )

        let todayNoon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        let macTask = macStore.addTodo(title: "Mac 创建的待办", reminderDate: todayNoon)!
        let iosTask = iosStore.addTodo(title: "iPhone 创建的待办", reminderDate: nil)!

        let macEnabled = await macStore.setICloudSyncEnabled(true)
        let iosEnabled = await iosStore.setICloudSyncEnabled(true)
        XCTAssertTrue(macEnabled)
        XCTAssertTrue(iosEnabled)

        XCTAssertEqual(Set(iosStore.items.map(\.id)), Set([macTask.id, iosTask.id]))
        XCTAssertEqual(iosBadge.latestCount, 1)

        await macStore.syncWithCloudNow()
        XCTAssertEqual(Set(macStore.items.map(\.id)), Set([macTask.id, iosTask.id]))

        macStore.deleteTodo(id: macTask.id)
        await macStore.syncWithCloudNow()
        await iosStore.syncWithCloudNow()

        XCTAssertEqual(iosStore.items.map(\.id), [iosTask.id])
        XCTAssertEqual(iosBadge.latestCount, 0)

        await macStore.setICloudSyncEnabled(false)
        await iosStore.setICloudSyncEnabled(false)
    }

    func testIOSEveningSmartDateParsing() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 14, minute: 0))!

        let parsed = SmartDateParser.parse("今晚 8点 开会", now: now, calendar: calendar)
        XCTAssertEqual(parsed?.cleanedTitle, "开会")
        XCTAssertEqual(
            parsed?.reminderDate,
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 20, minute: 0))
        )
    }

    func testDefaultICloudContainerIdentifierMatchesEntitlements() {
        XCTAssertEqual(ICloudDriveSyncService.defaultContainerIdentifier, "iCloud.com.ohmytodo.app")
    }

    func testCrossDeviceICloudSyncMergesGroupsAndGroupDeletionPreservesTodos() async throws {
        let cloudRoot = rootDir.appendingPathComponent("SharedICloudGroups", isDirectory: true)
        try FileManager.default.createDirectory(at: cloudRoot, withIntermediateDirectories: true)

        let macDefaults = UserDefaults(suiteName: "\(suiteName!).mac.groups")!
        let iosDefaults = UserDefaults(suiteName: "\(suiteName!).ios.groups")!
        defer {
            UserDefaults.standard.removePersistentDomain(forName: "\(suiteName!).mac.groups")
            UserDefaults.standard.removePersistentDomain(forName: "\(suiteName!).ios.groups")
        }

        let macStore = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("mac_groups/todos.json")),
            notificationService: IOSTestNotificationService(),
            dockBadgeService: IOSTestBadgeService(),
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: cloudRoot),
            userDefaults: macDefaults,
            autoStart: false
        )
        let iosStore = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("ios_groups/todos.json")),
            notificationService: IOSTestNotificationService(),
            dockBadgeService: IOSTestBadgeService(),
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: cloudRoot),
            userDefaults: iosDefaults,
            autoStart: false
        )

        let workGroup = macStore.addGroup(name: "工作", color: .indigo)!
        let macTodo = macStore.addTodo(title: "Mac 分组待办", reminderDate: nil, groupID: workGroup.id)!

        let macEnabled = await macStore.setICloudSyncEnabled(true)
        let iosEnabled = await iosStore.setICloudSyncEnabled(true)
        XCTAssertTrue(macEnabled)
        XCTAssertTrue(iosEnabled)

        XCTAssertEqual(iosStore.groups.map(\.id), [workGroup.id])
        XCTAssertEqual(iosStore.groups.first?.name, "工作")
        XCTAssertEqual(iosStore.items.first { $0.id == macTodo.id }?.groupID, workGroup.id)

        iosStore.deleteGroup(id: workGroup.id)
        await iosStore.syncWithCloudNow()
        await macStore.syncWithCloudNow()

        XCTAssertTrue(macStore.groups.isEmpty)
        XCTAssertEqual(macStore.items.count, 1)
        XCTAssertNil(macStore.items[0].groupID)

        await macStore.setICloudSyncEnabled(false)
        await iosStore.setICloudSyncEnabled(false)
    }

    func testCrossDeviceICloudSyncPropagatesGroupReordering() async throws {
        let cloudRoot = rootDir.appendingPathComponent("SharedICloudGroupOrder", isDirectory: true)
        try FileManager.default.createDirectory(at: cloudRoot, withIntermediateDirectories: true)

        let macDefaults = UserDefaults(suiteName: "\(suiteName!).mac.groupOrder")!
        let iosDefaults = UserDefaults(suiteName: "\(suiteName!).ios.groupOrder")!
        defer {
            UserDefaults.standard.removePersistentDomain(forName: "\(suiteName!).mac.groupOrder")
            UserDefaults.standard.removePersistentDomain(forName: "\(suiteName!).ios.groupOrder")
        }

        let macStore = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("mac_group_order/todos.json")),
            notificationService: IOSTestNotificationService(),
            dockBadgeService: IOSTestBadgeService(),
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: cloudRoot),
            userDefaults: macDefaults,
            autoStart: false,
            persistAsync: false
        )
        let iosStore = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("ios_group_order/todos.json")),
            notificationService: IOSTestNotificationService(),
            dockBadgeService: IOSTestBadgeService(),
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: cloudRoot),
            userDefaults: iosDefaults,
            autoStart: false,
            persistAsync: false
        )

        let growth = macStore.addGroup(name: "增长", color: .teal)!
        let work = macStore.addGroup(name: "工作", color: .blue)!
        let life = macStore.addGroup(name: "生活", color: .green)!

        let macEnabled = await macStore.setICloudSyncEnabled(true)
        let iosEnabled = await iosStore.setICloudSyncEnabled(true)
        XCTAssertTrue(macEnabled)
        XCTAssertTrue(iosEnabled)
        XCTAssertEqual(iosStore.groups.map(\.id), [growth.id, work.id, life.id])

        macStore.moveGroup(id: work.id, to: growth.id)
        macStore.moveGroup(id: life.id, to: growth.id)
        XCTAssertEqual(macStore.groups.map(\.id), [work.id, life.id, growth.id])

        await macStore.syncWithCloudNow()
        await iosStore.syncWithCloudNow()

        XCTAssertEqual(iosStore.groups.map(\.id), [work.id, life.id, growth.id])
        XCTAssertEqual(iosStore.groups.map(\.sortOrder), [0, 1, 2])

        await macStore.setICloudSyncEnabled(false)
        await iosStore.setICloudSyncEnabled(false)
    }

    func testIOSFilteredCompletionBannerAndGroupUndo() {
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(AppLanguage.english.rawValue, forKey: AppLanguage.defaultsKey)
        let store = TodoStore(
            persistence: JSONTodoPersistence(fileURL: rootDir.appendingPathComponent("banner.json")),
            notificationService: IOSTestNotificationService(),
            dockBadgeService: IOSTestBadgeService(),
            cloudSyncService: ICloudDriveSyncService(cloudRootURL: rootDir.appendingPathComponent("BannerCloud")),
            userDefaults: defaults,
            autoStart: false
        )

        let work = store.addGroup(name: "Work", color: .blue)!
        let home = store.addGroup(name: "Home", color: .green)!
        let workTodo = store.addTodo(title: "Ship v1.2", groupID: work.id)!
        _ = store.addTodo(title: "Buy milk", groupID: home.id)
        store.markCompleted(id: workTodo.id)

        XCTAssertNil(store.completionBanner)
        store.activeGroupFilter = .group(work.id)
        XCTAssertEqual(
            store.completionBanner,
            TodoCompletionBanner(title: "All done in “Work”", subtitle: "Completed in this group: 1.")
        )

        store.deleteGroup(id: work.id)
        XCTAssertEqual(store.undoBannerMessage, "Deleted group “Work”")
        store.undoLastAction()
        XCTAssertEqual(store.group(for: work.id)?.name, "Work")
        XCTAssertEqual(store.items.first { $0.id == workTodo.id }?.groupID, work.id)

        let activeTodo = store.addTodo(title: "Accidental swipe", groupID: home.id)!
        store.toggleCompletion(id: activeTodo.id)
        XCTAssertEqual(store.undoBannerMessage, "Completed “Accidental swipe”")
        store.undoLastAction()
        XCTAssertEqual(store.items.first { $0.id == activeTodo.id }?.isCompleted, false)
        XCTAssertNil(store.undoBannerMessage)
    }
}
