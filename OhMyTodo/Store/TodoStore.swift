import AppKit
import Foundation
import Observation
import os

/// Central observable state store coordinating persistence, notifications, iCloud sync, and Dock badge updates.
@MainActor
@Observable
final class TodoStore {
    private static let badgeModeDefaultsKey = "OhMyTodo.badgeCountMode"
    private static let logger = Logger(subsystem: "com.ohmytodo.app", category: "TodoStore")

    private var allRecords: [TodoItem] = []

    var items: [TodoItem] {
        allRecords.filter { !$0.isDeleted }
    }

    var badgeMode: BadgeCountMode {
        didSet {
            userDefaults.set(badgeMode.rawValue, forKey: Self.badgeModeDefaultsKey)
            updateDockBadge()
        }
    }
    var now: Date = Date()
    var notificationAuthStatus: NotificationAuthStatus = .notDetermined
    var selectedTodoID: UUID?
    var focusQuickAddToken: Int = 0
    private(set) var undoBannerMessage: String?
    private(set) var syncState: ICloudSyncState = .disabled
    private(set) var isICloudSyncEnabled: Bool = false

    private let persistence: TodoPersistenceProtocol
    private let notificationService: NotificationServiceProtocol
    private let dockBadgeService: DockBadgeServiceProtocol
    private let cloudSyncService: CloudSyncServiceProtocol
    private let userDefaults: UserDefaults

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
        autoStart: Bool = !RuntimeEnvironment.isRunningTests
    ) {
        self.persistence = persistence
        self.notificationService = notificationService
        self.dockBadgeService = dockBadgeService
        self.cloudSyncService = cloudSyncService
        self.userDefaults = userDefaults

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

    // MARK: - Computed Properties

    var sortedItems: [TodoItem] {
        TodoSorter.sort(items, now: now)
    }

    var activeItems: [TodoItem] {
        sortedItems.filter { !$0.isCompleted }
    }

    var completedSectionItems: [TodoItem] {
        sortedItems.filter { $0.isCompleted }
    }

    var activeCount: Int {
        items.reduce(into: 0) { if !$1.isCompleted { $0 += 1 } }
    }

    var datedActiveCount: Int {
        items.reduce(into: 0) { if !$1.isCompleted && $1.reminderDate != nil { $0 += 1 } }
    }

    var completedCount: Int {
        items.reduce(into: 0) { if $1.isCompleted { $0 += 1 } }
    }

    var badgeCount: Int {
        TodoSorter.badgeCount(for: items, mode: badgeMode, now: now)
    }

    var iCloudSyncDirectoryURL: URL? {
        cloudSyncService.syncDirectoryURL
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

    func refreshNow() {
        now = Date()
        updateDockBadge()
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
            guard cloudSyncService.isAvailable else {
                isICloudSyncEnabled = false
                syncState = .unavailable("未检测到 iCloud Drive，请先在系统设置中开启 iCloud 云盘")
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
            saveLocalRecords()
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
                    syncState = .error("无权访问 iCloud Drive，请在「系统设置 → 隐私与安全性 → 文件与文件夹」中允许 OhMyTodo 访问")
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
                try? await Task.sleep(for: .seconds(30))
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
    }

    // MARK: - Private Helpers

    private func recordDeletedIDs(_ ids: [UUID], message: String) {
        undoDismissTask?.cancel()
        recentlyDeletedIDs = ids
        undoBannerMessage = message
        undoDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.dismissUndoBanner()
        }
    }

    private func persistAndUpdateBadge() {
        saveLocalRecords()
        updateDockBadge()
        scheduleCloudPush()
    }

    private func saveLocalRecords() {
        do {
            try persistence.save(allRecords)
        } catch {
            Self.logger.error("Failed saving local todos: \(error.localizedDescription, privacy: .public)")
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
