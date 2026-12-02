#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import Foundation
import Observation
import os

/// Central observable state store coordinating persistence, notifications, iCloud sync, and app icon badge updates.
@MainActor
@Observable
final class TodoStore {
    private static let badgeModeDefaultsKey = "OhMyTodo.badgeCountMode"
    private nonisolated static let logger = Logger(subsystem: "com.ohmytodo.app", category: "TodoStore")

    @ObservationIgnored private var allRecords: [TodoItem] = []

    // MARK: - Single-Pass Cached Derived State

    private(set) var items: [TodoItem] = []
    private(set) var sortedItems: [TodoItem] = []
    private(set) var activeItems: [TodoItem] = []
    private(set) var completedSectionItems: [TodoItem] = []
    private(set) var overdueItems: [TodoItem] = []
    private(set) var todayItems: [TodoItem] = []
    private(set) var upcomingItems: [TodoItem] = []
    private(set) var undatedItems: [TodoItem] = []

    private(set) var activeCount: Int = 0
    private(set) var overdueCount: Int = 0
    private(set) var todayCount: Int = 0
    private(set) var datedActiveCount: Int = 0
    private(set) var completedCount: Int = 0
    private(set) var completedTodayCount: Int = 0
    private(set) var badgeCount: Int = 0

    // MARK: - UI Navigation & Action State

    var badgeMode: BadgeCountMode {
        didSet {
            userDefaults.set(badgeMode.rawValue, forKey: Self.badgeModeDefaultsKey)
            recomputeDerivedState()
            updateDockBadge()
        }
    }
    var now: Date = Date()
    var notificationAuthStatus: NotificationAuthStatus = .notDetermined
    var selectedTodoID: UUID?
    var activeFilter: TodoFilter = .all
    var searchQuery: String = ""
    var isSearchVisible: Bool = false

    var focusQuickAddToken: Int = 0
    var focusSearchToken: Int = 0
    var editSelectedToken: Int = 0
    var datePickerSelectedToken: Int = 0
    var toggleCompletedSectionToken: Int = 0
    private(set) var undoBannerToken: Int = 0

    private(set) var undoBannerMessage: String?
    private(set) var syncState: ICloudSyncState = .disabled
    private(set) var isICloudSyncEnabled: Bool = false

    private let persistence: TodoPersistenceProtocol
    private let notificationService: NotificationServiceProtocol
    private let dockBadgeService: DockBadgeServiceProtocol
    private let cloudSyncService: CloudSyncServiceProtocol
    private let userDefaults: UserDefaults
    @ObservationIgnored private let persistAsync: Bool
    @ObservationIgnored private let persistenceQueue = DispatchQueue(label: "com.ohmytodo.persistence", qos: .utility)

    @ObservationIgnored private var clockTask: Task<Void, Never>?
    @ObservationIgnored private var dayChangeTask: Task<Void, Never>?
    @ObservationIgnored private var wakeTask: Task<Void, Never>?
    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var undoDismissTask: Task<Void, Never>?
    @ObservationIgnored private var cloudPushTask: Task<Void, Never>?
    @ObservationIgnored private var recentlyDeletedIDs: [UUID] = []
    @ObservationIgnored private var isSyncInProgress: Bool = false
    @ObservationIgnored private var pendingResyncRequested: Bool = false

    init(
        persistence: TodoPersistenceProtocol = JSONTodoPersistence(),
        notificationService: NotificationServiceProtocol = SystemNotificationService(),
        dockBadgeService: DockBadgeServiceProtocol = SystemDockBadgeService(),
        cloudSyncService: CloudSyncServiceProtocol = ICloudDriveSyncService(),
        userDefaults: UserDefaults = .standard,
        autoStart: Bool = !RuntimeEnvironment.isRunningTests,
        persistAsync: Bool = !RuntimeEnvironment.isRunningTests
    ) {
        self.persistence = persistence
        self.notificationService = notificationService
        self.dockBadgeService = dockBadgeService
        self.cloudSyncService = cloudSyncService
        self.userDefaults = userDefaults
        self.persistAsync = persistAsync

        if let raw = userDefaults.string(forKey: Self.badgeModeDefaultsKey),
           let savedMode = BadgeCountMode(rawValue: raw) {
            self.badgeMode = savedMode
        } else {
            self.badgeMode = .todayAndOverdue
        }

        do {
            self.allRecords = try persistence.load()
        } catch {
            Self.logger.error("Failed loading local todos: \(error.localizedDescription, privacy: .public)")
            self.allRecords = []
        }

        recomputeDerivedState()
        self.dockBadgeService.updateBadge(count: badgeCount)

        if autoStart {
            self.notificationService.configureCategories()
            startClockObservers()
            Task { @MainActor [weak self] in
                guard let self else { return }
                var status = await self.notificationService.currentAuthorizationStatus()
                if status == .notDetermined {
                    status = await self.notificationService.requestAuthorization()
                }
                self.notificationAuthStatus = status
                if status == .authorized {
                    self.notificationService.syncAll(items: self.items)
                }
            }
        }
    }

    deinit {
        clockTask?.cancel()
        dayChangeTask?.cancel()
        wakeTask?.cancel()
        activeTask?.cancel()
        undoDismissTask?.cancel()
        cloudPushTask?.cancel()
    }

    var iCloudSyncDirectoryURL: URL? {
        cloudSyncService.syncDirectoryURL
    }

    // MARK: - Filtered Views & Selection Navigation

    func filteredActiveItems() -> [TodoItem] {
        let base: [TodoItem] = switch activeFilter {
        case .all:
            activeItems
        case .today:
            overdueItems + todayItems
        case .scheduled:
            overdueItems + todayItems + upcomingItems
        }

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }

    func filteredCompletedItems() -> [TodoItem] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return completedSectionItems }
        return completedSectionItems.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }

    func selectAdjacentTodo(delta: Int, includeCompleted: Bool) {
        var visible = filteredActiveItems()
        if includeCompleted {
            visible.append(contentsOf: filteredCompletedItems())
        }
        guard !visible.isEmpty else { return }

        if let current = selectedTodoID,
           let index = visible.firstIndex(where: { $0.id == current }) {
            let nextIndex = min(max(index + delta, 0), visible.count - 1)
            selectedTodoID = visible[nextIndex].id
        } else {
            selectedTodoID = delta >= 0 ? visible.first?.id : visible.last?.id
        }
    }

    // MARK: - Mutations

    @discardableResult
    func addTodo(title: String, reminderDate: Date? = nil) -> TodoItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let current = Date()
        now = current

        let item = TodoItem(
            title: trimmed,
            isCompleted: false,
            reminderDate: reminderDate,
            createdAt: current,
            completedAt: nil,
            updatedAt: current,
            deletedAt: nil
        )
        allRecords.append(item)
        selectedTodoID = item.id

        persistAndUpdateBadge()

        if reminderDate != nil {
            notificationService.schedule(for: item)
            if notificationAuthStatus == .notDetermined {
                requestAuthAndResync()
            }
        }

        return item
    }

    func toggleCompletion(id: UUID) {
        guard let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        let current = Date()
        now = current

        allRecords[index].isCompleted.toggle()
        allRecords[index].updatedAt = current
        if allRecords[index].isCompleted {
            allRecords[index].completedAt = current
            notificationService.cancel(for: id)
        } else {
            allRecords[index].completedAt = nil
            notificationService.schedule(for: allRecords[index])
        }

        persistAndUpdateBadge()
    }

    func markCompleted(id: UUID) {
        guard let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        guard !allRecords[index].isCompleted else { return }
        let current = Date()
        now = current

        allRecords[index].isCompleted = true
        allRecords[index].completedAt = current
        allRecords[index].updatedAt = current
        notificationService.cancel(for: id)

        persistAndUpdateBadge()
    }

    func renameTodo(id: UUID, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted })
        else {
            return
        }

        allRecords[index].title = trimmed
        allRecords[index].updatedAt = Date()
        persistAndUpdateBadge()
        if !allRecords[index].isCompleted && allRecords[index].reminderDate != nil {
            notificationService.schedule(for: allRecords[index])
        }
    }

    func updateReminder(id: UUID, date: Date?) {
        guard let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        let current = Date()
        now = current

        allRecords[index].reminderDate = date
        allRecords[index].updatedAt = current
        if date != nil, !allRecords[index].isCompleted {
            notificationService.schedule(for: allRecords[index])
            if notificationAuthStatus == .notDetermined {
                requestAuthAndResync()
            }
        } else {
            notificationService.cancel(for: id)
        }

        persistAndUpdateBadge()
    }

    func snooze(id: UUID, minutes: Int = 10) {
        guard let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        let current = Date()
        now = current

        let nextDate = TodoSorter.snoozedDate(
            from: allRecords[index].reminderDate,
            minutes: minutes,
            now: current
        )
        allRecords[index].isCompleted = false
        allRecords[index].completedAt = nil
        allRecords[index].reminderDate = nextDate
        allRecords[index].updatedAt = current

        notificationService.schedule(for: allRecords[index])
        persistAndUpdateBadge()
    }

    func deleteTodo(id: UUID) {
        guard let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        let current = Date()
        let title = allRecords[index].title

        allRecords[index].deletedAt = current
        allRecords[index].updatedAt = current

        if selectedTodoID == id {
            selectedTodoID = nil
        }
        notificationService.cancel(for: id)
        recordDeletedIDs([id], message: "已删除「\(title)」")
        persistAndUpdateBadge()
    }

    func clearCompleted() {
        let completedIndices = allRecords.indices.filter {
            !allRecords[$0].isDeleted && allRecords[$0].isCompleted
        }
        guard !completedIndices.isEmpty else { return }

        let current = Date()
        var deletedIDs: [UUID] = []
        for index in completedIndices {
            let id = allRecords[index].id
            allRecords[index].deletedAt = current
            allRecords[index].updatedAt = current
            notificationService.cancel(for: id)
            deletedIDs.append(id)
        }

        if let selectedTodoID, deletedIDs.contains(selectedTodoID) {
            self.selectedTodoID = nil
        }
        recordDeletedIDs(deletedIDs, message: "已清理 \(deletedIDs.count) 项已完成待办")
        persistAndUpdateBadge()
    }

    func undoLastDeletion() {
        guard !recentlyDeletedIDs.isEmpty else { return }
        let restoreIDs = Set(recentlyDeletedIDs)
        let current = Date()

        for index in allRecords.indices where restoreIDs.contains(allRecords[index].id) {
            allRecords[index].deletedAt = nil
            allRecords[index].updatedAt = current
            if !allRecords[index].isCompleted && allRecords[index].reminderDate != nil {
                notificationService.schedule(for: allRecords[index])
            }
        }

        dismissUndoBanner()
        persistAndUpdateBadge()
    }

    func dismissUndoBanner() {
        undoDismissTask?.cancel()
        undoDismissTask = nil
        recentlyDeletedIDs = []
        undoBannerMessage = nil
    }

    func toggleBadgeMode() {
        badgeMode = badgeMode.toggled
    }

    func requestQuickAddFocus() {
        focusQuickAddToken += 1
    }

    func requestSearchFocus() {
        isSearchVisible = true
        focusSearchToken += 1
    }

    func requestEditSelected() {
        if selectedTodoID != nil {
            editSelectedToken += 1
        }
    }

    func requestDatePickerSelected() {
        if selectedTodoID != nil {
            datePickerSelectedToken += 1
        }
    }

    func requestToggleCompletedSection() {
        toggleCompletedSectionToken += 1
    }

    func refreshNow() {
        now = Date()
        recomputeDerivedState()
        updateDockBadge()
    }

    func flushPendingSave() {
        guard persistAsync else { return }
        persistenceQueue.sync {}
    }

    func refreshNotificationAuthStatus() async {
        let previous = notificationAuthStatus
        let current = await notificationService.currentAuthorizationStatus()
        notificationAuthStatus = current
        if previous != .authorized && current == .authorized {
            notificationService.syncAll(items: items)
        }
    }

    func requestNotificationPermission() async {
        let status = await notificationService.requestAuthorization()
        notificationAuthStatus = status
        if status == .authorized {
            notificationService.syncAll(items: items)
        }
    }

    func sendTestNotification() async -> NotificationTestResult {
        let result = await notificationService.sendTestNotification(delaySeconds: 3)
        await refreshNotificationAuthStatus()
        return result
    }

    // MARK: - iCloud Sync

    @discardableResult
    func setICloudSyncEnabled(_ enabled: Bool) async -> Bool {
        if enabled {
            let available = await cloudSyncService.resolveAvailability()
            guard available else {
                isICloudSyncEnabled = false
                syncState = .unavailable("未检测到 iCloud 容器，请确认设备已登录 Apple 账号并开启 iCloud 云盘")
                return false
            }

            isICloudSyncEnabled = true
            cloudSyncService.startMonitoring { [weak self] in
                Task { @MainActor [weak self] in
                    await self?.syncWithCloudNow()
                }
            }
            await syncWithCloudNow()
            return true
        } else {
            cloudPushTask?.cancel()
            cloudPushTask = nil
            pendingResyncRequested = false
            cloudSyncService.stopMonitoring()
            isICloudSyncEnabled = false
            syncState = .disabled
            saveLocalRecords(immediate: true)
            return false
        }
    }

    func syncWithCloudNow() async {
        guard isICloudSyncEnabled else { return }
        if isSyncInProgress {
            pendingResyncRequested = true
            return
        }

        isSyncInProgress = true
        defer {
            isSyncInProgress = false
            pendingResyncRequested = false
        }

        repeat {
            pendingResyncRequested = false
            syncState = .syncing

            do {
                let remote = try await cloudSyncService.readRemoteRecords()
                let current = Date()
                let merged = TodoSyncMerger.merge(
                    local: allRecords,
                    remote: remote ?? [],
                    now: current
                )

                let localNormalized = TodoSyncMerger.normalizedForComparison(allRecords)
                if localNormalized != merged {
                    allRecords = merged
                    recomputeDerivedState()
                    saveLocalRecords()
                    notificationService.syncAll(items: items)
                    updateDockBadge()
                }

                let remoteNeedsWrite: Bool
                if let remote {
                    remoteNeedsWrite = TodoSyncMerger.normalizedForComparison(remote) != merged
                } else {
                    remoteNeedsWrite = true
                }

                if remoteNeedsWrite {
                    try await cloudSyncService.writeRemoteRecords(merged)
                    if TodoSyncMerger.normalizedForComparison(allRecords) != merged {
                        pendingResyncRequested = true
                    }
                }

                syncState = .synced(Date())
            } catch {
                if Self.isPermissionError(error) {
                    syncState = .error("无权访问 iCloud 容器，请在系统设置中确认已允许 OhMyTodo 使用 iCloud 云盘")
                } else {
                    syncState = .error("同步失败：\(error.localizedDescription)")
                }
                pendingResyncRequested = false
            }
        } while pendingResyncRequested && isICloudSyncEnabled
    }

    // MARK: - Clock & Lifecycle

    func startClockObservers() {
        guard clockTask == nil else { return }

        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let sec = Calendar.current.component(.second, from: Date())
                let delay = max(1.0, Double(60 - sec) + 0.15)
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { break }
                self?.refreshNow()
            }
        }

        dayChangeTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) {
                guard !Task.isCancelled else { break }
                self?.refreshNow()
            }
        }

        #if os(macOS)
        wakeTask = Task { @MainActor [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didWakeNotification) {
                guard !Task.isCancelled else { break }
                self?.refreshNow()
                if self?.isICloudSyncEnabled == true {
                    await self?.syncWithCloudNow()
                }
            }
        }

        activeTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                guard !Task.isCancelled else { break }
                self?.refreshNow()
                await self?.refreshNotificationAuthStatus()
                if self?.isICloudSyncEnabled == true {
                    await self?.syncWithCloudNow()
                }
            }
        }
        #elseif os(iOS)
        wakeTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification) {
                guard !Task.isCancelled else { break }
                self?.flushPendingSave()
            }
        }

        activeTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                guard !Task.isCancelled else { break }
                self?.refreshNow()
                await self?.refreshNotificationAuthStatus()
                if self?.isICloudSyncEnabled == true {
                    await self?.syncWithCloudNow()
                }
            }
        }
        #endif
    }

    // MARK: - Private Helpers

    private func recomputeDerivedState() {
        let currentNow = now
        let calendar = Calendar.current
        let todayEnd = TodoSorter.endOfDay(for: currentNow, calendar: calendar)

        let liveItems = allRecords.filter { !$0.isDeleted }
        let sorted = TodoSorter.sort(liveItems, now: currentNow, calendar: calendar)

        var nextActive: [TodoItem] = []
        var nextCompleted: [TodoItem] = []
        var nextOverdue: [TodoItem] = []
        var nextToday: [TodoItem] = []
        var nextUpcoming: [TodoItem] = []
        var nextUndated: [TodoItem] = []
        var nextDatedActive = 0
        var nextCompletedToday = 0

        for item in sorted {
            if item.isCompleted {
                nextCompleted.append(item)
                if let completedAt = item.completedAt,
                   calendar.isDate(completedAt, inSameDayAs: currentNow) {
                    nextCompletedToday += 1
                }
            } else {
                nextActive.append(item)
                if let reminderDate = item.reminderDate {
                    nextDatedActive += 1
                    if reminderDate <= currentNow {
                        nextOverdue.append(item)
                    } else if reminderDate <= todayEnd {
                        nextToday.append(item)
                    } else {
                        nextUpcoming.append(item)
                    }
                } else {
                    nextUndated.append(item)
                }
            }
        }

        let nextTodayCount = nextOverdue.count + nextToday.count
        let nextBadgeCount: Int = switch badgeMode {
        case .todayAndOverdue:
            nextTodayCount
        case .allDated:
            nextDatedActive
        }

        if items != liveItems { items = liveItems }
        if sortedItems != sorted { sortedItems = sorted }
        if activeItems != nextActive { activeItems = nextActive }
        if completedSectionItems != nextCompleted { completedSectionItems = nextCompleted }
        if overdueItems != nextOverdue { overdueItems = nextOverdue }
        if todayItems != nextToday { todayItems = nextToday }
        if upcomingItems != nextUpcoming { upcomingItems = nextUpcoming }
        if undatedItems != nextUndated { undatedItems = nextUndated }

        if activeCount != nextActive.count { activeCount = nextActive.count }
        if overdueCount != nextOverdue.count { overdueCount = nextOverdue.count }
        if todayCount != nextTodayCount { todayCount = nextTodayCount }
        if datedActiveCount != nextDatedActive { datedActiveCount = nextDatedActive }
        if completedCount != nextCompleted.count { completedCount = nextCompleted.count }
        if completedTodayCount != nextCompletedToday { completedTodayCount = nextCompletedToday }
        if badgeCount != nextBadgeCount { badgeCount = nextBadgeCount }
    }

    private func recordDeletedIDs(_ ids: [UUID], message: String) {
        undoDismissTask?.cancel()
        recentlyDeletedIDs = ids
        undoBannerMessage = message
        undoBannerToken += 1
        undoDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.dismissUndoBanner()
        }
    }

    private func persistAndUpdateBadge() {
        recomputeDerivedState()
        saveLocalRecords()
        updateDockBadge()
        scheduleCloudPush()
    }

    private func saveLocalRecords(immediate: Bool = false) {
        let persistence = self.persistence
        let snapshot = self.allRecords

        if !persistAsync {
            do {
                try persistence.save(snapshot)
            } catch {
                Self.logger.error("Failed saving local todos: \(error.localizedDescription, privacy: .public)")
            }
            return
        }

        if immediate {
            persistenceQueue.sync {
                do {
                    try persistence.save(snapshot)
                } catch {
                    Self.logger.error("Failed saving local todos: \(error.localizedDescription, privacy: .public)")
                }
            }
            return
        }

        persistenceQueue.async {
            do {
                try persistence.save(snapshot)
            } catch {
                Self.logger.error("Failed saving local todos: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func scheduleCloudPush() {
        guard isICloudSyncEnabled else { return }
        cloudPushTask?.cancel()
        cloudPushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await self?.syncWithCloudNow()
        }
    }

    private func updateDockBadge() {
        dockBadgeService.updateBadge(count: badgeCount)
    }

    private func requestAuthAndResync() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.requestNotificationPermission()
        }
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain &&
            (nsError.code == NSFileReadNoPermissionError || nsError.code == NSFileWriteNoPermissionError) {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(EPERM) {
            return true
        }
        return false
    }
}
