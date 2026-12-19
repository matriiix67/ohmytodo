#if os(macOS)
import AppKit
#endif
import Foundation
import Observation
import os

struct TodoGroupSection: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let color: TodoGroupColor?
    let groupID: UUID?
    let items: [TodoItem]
}

struct TodoTimeTierSection: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let items: [TodoItem]
}

struct TodoCompletionBanner: Equatable, Sendable {
    let title: String
    let subtitle: String
}

@MainActor
@Observable
final class TodoStore {
    private static let badgeModeDefaultsKey = "OhMyTodo.badgeCountMode"
    private static let groupingModeDefaultsKey = "OhMyTodo.groupingMode"
    private nonisolated static let logger = Logger(subsystem: "com.ohmytodo.app", category: "TodoStore")

    @ObservationIgnored private var allRecords: [TodoItem] = []
    @ObservationIgnored private var allGroupRecords: [TodoGroup] = []

    private(set) var groups: [TodoGroup] = []
    private(set) var groupsByID: [UUID: TodoGroup] = [:]
    private(set) var groupActiveCounts: [UUID: Int] = [:]
    private(set) var ungroupedActiveCount: Int = 0
    private(set) var cachedTodayEnd: Date = TodoSorter.endOfDay(for: Date())
    private(set) var language: AppLanguage
    private(set) var headerDateText: String = ""

    private(set) var displayedActiveItems: [TodoItem] = []
    private(set) var displayedCompletedItems: [TodoItem] = []
    private(set) var displayedTimeTiers: [TodoTimeTierSection] = []
    private(set) var allActiveTimeTiers: [TodoTimeTierSection] = []
    private(set) var displayedGroupSections: [TodoGroupSection] = []
    private(set) var completionBanner: TodoCompletionBanner?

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

    var badgeMode: BadgeCountMode {
        didSet {
            userDefaults.set(badgeMode.rawValue, forKey: Self.badgeModeDefaultsKey)
            recomputeDerivedState()
            updateDockBadge()
        }
    }
    var groupingMode: TodoGroupingMode {
        didSet {
            userDefaults.set(groupingMode.rawValue, forKey: Self.groupingModeDefaultsKey)
            if oldValue != groupingMode {
                recomputeFilteredViews()
            }
        }
    }
    var now: Date = Date()
    var notificationAuthStatus: NotificationAuthStatus = .notDetermined
    var selectedTodoID: UUID?
    var activeFilter: TodoFilter = .all {
        didSet {
            if oldValue != activeFilter {
                recomputeFilteredViews()
            }
        }
    }
    var activeGroupFilter: TodoGroupFilter = .all {
        didSet {
            if oldValue != activeGroupFilter {
                recomputeFilteredViews()
            }
        }
    }
    var searchQuery: String = "" {
        didSet {
            if oldValue != searchQuery {
                recomputeFilteredViews()
            }
        }
    }
    var isSearchVisible: Bool = false

    var focusQuickAddToken: Int = 0
    var focusSearchToken: Int = 0
    var editSelectedToken: Int = 0
    var datePickerSelectedToken: Int = 0
    var toggleCompletedSectionToken: Int = 0
    private(set) var undoBannerToken: Int = 0

    private enum UndoableAction {
        case deletedSingle(id: UUID, title: String)
        case clearedCompleted(ids: [UUID])
        case completedSingle(id: UUID, title: String, previousCompletedAt: Date?)
        case deletedGroup(groupID: UUID, groupName: String, affectedTodoIDs: [UUID])
    }

    private var pendingUndoAction: UndoableAction?
    var undoBannerMessage: String? {
        guard let pendingUndoAction else { return nil }
        switch pendingUndoAction {
        case .deletedSingle(_, let title):
            return language.text("已删除「%@」", title)
        case .clearedCompleted(let ids):
            return language.text("已清理 %lld 项已完成待办", ids.count)
        case .completedSingle(_, let title, _):
            return language.text("已完成「%@」", title)
        case .deletedGroup(_, let groupName, _):
            return language.text("已删除分组「%@」", groupName)
        }
    }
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
    @ObservationIgnored private var placeholderTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private let placeholderTimeoutSeconds: TimeInterval
    @ObservationIgnored private var isSyncInProgress: Bool = false
    @ObservationIgnored private var pendingResyncRequested: Bool = false
    @ObservationIgnored private var desiredICloudSyncEnabled: Bool = false
    @ObservationIgnored private var iCloudEnableGeneration: UInt64 = 0
    @ObservationIgnored private var enableICloudTask: Task<Bool, Never>?
    @ObservationIgnored private var lastTimestampMs: Int64 = 0

    init(
        persistence: TodoPersistenceProtocol = JSONTodoPersistence(),
        notificationService: NotificationServiceProtocol = SystemNotificationService(),
        dockBadgeService: DockBadgeServiceProtocol = SystemDockBadgeService(),
        cloudSyncService: CloudSyncServiceProtocol = ICloudDriveSyncService(),
        userDefaults: UserDefaults = .standard,
        autoStart: Bool = !RuntimeEnvironment.isRunningTests,
        persistAsync: Bool = !RuntimeEnvironment.isRunningTests,
        placeholderTimeoutSeconds: TimeInterval = 12.0
    ) {
        self.persistence = persistence
        self.notificationService = notificationService
        self.dockBadgeService = dockBadgeService
        self.cloudSyncService = cloudSyncService
        self.userDefaults = userDefaults
        self.language = AppLanguage.saved(in: userDefaults).resolved()
        self.persistAsync = persistAsync
        self.placeholderTimeoutSeconds = placeholderTimeoutSeconds

        if let raw = userDefaults.string(forKey: Self.badgeModeDefaultsKey),
           let savedMode = BadgeCountMode(rawValue: raw) {
            self.badgeMode = savedMode
        } else {
            self.badgeMode = .todayAndOverdue
        }

        if let raw = userDefaults.string(forKey: Self.groupingModeDefaultsKey),
           let savedGrouping = TodoGroupingMode(rawValue: raw) {
            self.groupingMode = savedGrouping
        } else {
            self.groupingMode = .byTime
        }

        var shouldPersistPrunedSnapshot = false
        do {
            let loaded = try persistence.loadSnapshot()
            let prunedResult = TodoSyncMerger.pruneExpiredTombstones(loaded)
            self.allRecords = prunedResult.snapshot.items
            self.allGroupRecords = prunedResult.snapshot.groups
            shouldPersistPrunedSnapshot = prunedResult.didPrune
        } catch {
            Self.logger.error("Failed loading local todos: \(error.localizedDescription, privacy: .public)")
            self.allRecords = []
            self.allGroupRecords = []
        }

        recomputeDerivedState()
        if shouldPersistPrunedSnapshot {
            saveLocalRecords()
        }
        self.dockBadgeService.updateBadge(count: badgeCount)

        if autoStart {
            self.notificationService.configureCategories()
            startClockObservers()
            Task { @MainActor [weak self] in
                guard let self else { return }
                var status = await self.notificationService.currentAuthorizationStatus()
                if status == .notDetermined && self.datedActiveCount > 0 {
                    status = await self.notificationService.requestAuthorization()
                }
                self.notificationAuthStatus = status
                if status == .authorized {
                    self.notificationService.syncAll(items: self.sortedItems)
                    self.updateDockBadge()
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
        placeholderTimeoutTask?.cancel()
        enableICloudTask?.cancel()
    }

    var iCloudSyncDirectoryURL: URL? {
        cloudSyncService.syncDirectoryURL
    }

    func group(for id: UUID?) -> TodoGroup? {
        guard let id else { return nil }
        return groupsByID[id]
    }

    var defaultNewTodoGroupID: UUID? {
        if case .group(let id) = activeGroupFilter {
            return group(for: id)?.id
        }
        return nil
    }

    func activeCount(for filter: TodoGroupFilter) -> Int {
        switch filter {
        case .all:
            return activeCount
        case .ungrouped:
            return ungroupedActiveCount
        case .group(let id):
            return groupActiveCounts[id] ?? 0
        }
    }

    func groupedActiveSections(from sourceItems: [TodoItem]) -> [TodoGroupSection] {
        var itemsByGroupID: [UUID: [TodoItem]] = [:]
        var ungrouped: [TodoItem] = []

        for item in sourceItems {
            if let validGroup = group(for: item.groupID) {
                itemsByGroupID[validGroup.id, default: []].append(item)
            } else {
                ungrouped.append(item)
            }
        }

        var sections: [TodoGroupSection] = []
        for group in groups {
            if let groupItems = itemsByGroupID[group.id], !groupItems.isEmpty {
                sections.append(
                    TodoGroupSection(
                        id: "group-\(group.id.uuidString)",
                        title: group.name,
                        color: group.color,
                        groupID: group.id,
                        items: groupItems
                    )
                )
            }
        }

        if !ungrouped.isEmpty {
            sections.append(
                TodoGroupSection(
                    id: "group-ungrouped",
                    title: language.text("未分组"),
                    color: nil,
                    groupID: nil,
                    items: ungrouped
                )
            )
        }

        return sections
    }

    func timeTierSections(from sourceItems: [TodoItem]) -> [TodoTimeTierSection] {
        let currentNow = now
        let todayEnd = cachedTodayEnd

        var overdue: [TodoItem] = []
        var today: [TodoItem] = []
        var upcoming: [TodoItem] = []
        var undated: [TodoItem] = []

        for item in sourceItems where !item.isCompleted {
            if let reminderDate = item.reminderDate {
                if reminderDate <= currentNow {
                    overdue.append(item)
                } else if reminderDate <= todayEnd {
                    today.append(item)
                } else {
                    upcoming.append(item)
                }
            } else {
                undated.append(item)
            }
        }

        var sections: [TodoTimeTierSection] = []
        if !overdue.isEmpty {
            sections.append(TodoTimeTierSection(id: "overdue", title: language.text("已逾期"), items: overdue))
        }
        if !today.isEmpty {
            sections.append(TodoTimeTierSection(id: "today", title: language.text("今天"), items: today))
        }
        if !upcoming.isEmpty {
            sections.append(TodoTimeTierSection(id: "upcoming", title: language.text("即将到来"), items: upcoming))
        }
        if !undated.isEmpty {
            sections.append(TodoTimeTierSection(id: "undated", title: language.text("待安排"), items: undated))
        }
        return sections
    }

    private func matchesActiveGroupFilter(_ item: TodoItem) -> Bool {
        switch activeGroupFilter {
        case .all:
            return true
        case .ungrouped:
            return group(for: item.groupID) == nil
        case .group(let id):
            return item.groupID == id
        }
    }

    func filteredActiveItems() -> [TodoItem] {
        displayedActiveItems
    }

    func filteredCompletedItems() -> [TodoItem] {
        displayedCompletedItems
    }

    func selectAdjacentTodo(delta: Int, includeCompleted: Bool, excludingIDs: Set<UUID> = []) {
        let orderedActive: [TodoItem]
        if groupingMode == .byGroup && activeGroupFilter == .all && !displayedGroupSections.isEmpty {
            orderedActive = displayedGroupSections.flatMap(\.items)
        } else {
            orderedActive = displayedActiveItems
        }
        var visible = excludingIDs.isEmpty ? orderedActive : orderedActive.filter { !excludingIDs.contains($0.id) }
        if includeCompleted {
            let completed = excludingIDs.isEmpty
                ? displayedCompletedItems
                : displayedCompletedItems.filter { !excludingIDs.contains($0.id) }
            visible.append(contentsOf: completed)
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

    private func nextSyncTimestamp() -> Date {
        let nowMs = TodoSyncMerger.milliseconds(Date())
        let nextMs = max(nowMs, lastTimestampMs + 1)
        lastTimestampMs = nextMs
        return TodoSyncMerger.date(fromMilliseconds: nextMs)
    }

    @discardableResult
    func addTodo(title: String, reminderDate: Date? = nil, groupID: UUID? = nil) -> TodoItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let current = nextSyncTimestamp()
        now = current
        let resolvedGroupID = group(for: groupID)?.id

        let item = TodoItem(
            title: trimmed,
            isCompleted: false,
            reminderDate: reminderDate,
            groupID: resolvedGroupID,
            createdAt: current,
            completedAt: nil,
            updatedAt: current,
            deletedAt: nil
        )
        allRecords.append(item)
        selectedTodoID = item.id

        let todayEnd = TodoSorter.endOfDay(for: current)
        let matchesTimeFilter: Bool = switch activeFilter {
        case .all:
            true
        case .today:
            reminderDate.map { $0 <= todayEnd } ?? false
        case .scheduled:
            reminderDate != nil
        }
        if !matchesTimeFilter {
            activeFilter = .all
        }

        let matchesGroupFilter: Bool = switch activeGroupFilter {
        case .all:
            true
        case .ungrouped:
            resolvedGroupID == nil
        case .group(let activeGroupID):
            resolvedGroupID == activeGroupID
        }
        if !matchesGroupFilter {
            activeGroupFilter = .all
        }

        persistAndUpdateBadge()

        if reminderDate != nil {
            notificationService.schedule(for: item)
            if notificationAuthStatus == .notDetermined {
                requestAuthAndResync()
            }
        }

        return item
    }

    @discardableResult
    func addGroup(name: String, color: TodoGroupColor = .blue) -> TodoGroup? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let current = nextSyncTimestamp()
        let nextOrder = (groups.map(\.sortOrder).max() ?? -1) + 1
        let group = TodoGroup(
            name: trimmed,
            color: color,
            sortOrder: nextOrder,
            createdAt: current,
            updatedAt: current,
            deletedAt: nil
        )
        allGroupRecords.append(group)
        persistAndUpdateBadge()
        return group
    }

    func updateGroup(id: UUID, name: String, color: TodoGroupColor) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = allGroupRecords.firstIndex(where: { $0.id == id && !$0.isDeleted })
        else {
            return
        }

        allGroupRecords[index].name = trimmed
        allGroupRecords[index].color = color
        allGroupRecords[index].updatedAt = nextSyncTimestamp()
        persistAndUpdateBadge()
    }

    func reorderGroups(orderedIDs: [UUID]) {
        let currentLiveIDs = groups.map(\.id)
        guard currentLiveIDs.count > 1 else { return }

        let liveSet = Set(currentLiveIDs)
        var seen = Set<UUID>()
        var finalIDs: [UUID] = []
        finalIDs.reserveCapacity(currentLiveIDs.count)

        for id in orderedIDs where liveSet.contains(id) && seen.insert(id).inserted {
            finalIDs.append(id)
        }
        for id in currentLiveIDs where seen.insert(id).inserted {
            finalIDs.append(id)
        }

        let targetOrderByID = Dictionary(uniqueKeysWithValues: finalIDs.enumerated().map { ($1, $0) })
        let hasOrderChanges = allGroupRecords.contains { record in
            !record.isDeleted && targetOrderByID[record.id].map { $0 != record.sortOrder } == true
        }
        guard hasOrderChanges else { return }

        let current = nextSyncTimestamp()
        for index in allGroupRecords.indices where !allGroupRecords[index].isDeleted {
            if let targetOrder = targetOrderByID[allGroupRecords[index].id],
               allGroupRecords[index].sortOrder != targetOrder {
                allGroupRecords[index].sortOrder = targetOrder
                allGroupRecords[index].updatedAt = current
            }
        }

        persistAndUpdateBadge()
    }

    func moveGroup(id draggedID: UUID, to targetID: UUID) {
        guard draggedID != targetID else { return }
        var ids = groups.map(\.id)
        guard let fromIndex = ids.firstIndex(of: draggedID),
              let toIndex = ids.firstIndex(of: targetID)
        else {
            return
        }
        let moved = ids.remove(at: fromIndex)
        ids.insert(moved, at: toIndex)
        reorderGroups(orderedIDs: ids)
    }

    func moveGroups(fromOffsets source: IndexSet, toOffset destination: Int) {
        var ids = groups.map(\.id)
        let validSource = source.sorted().filter { ids.indices.contains($0) }
        guard !validSource.isEmpty else { return }
        let moving = validSource.map { ids[$0] }
        let removedBeforeDestination = validSource.filter { $0 < destination }.count
        for index in validSource.reversed() {
            ids.remove(at: index)
        }
        let insertIndex = min(max(0, destination - removedBeforeDestination), ids.count)
        ids.insert(contentsOf: moving, at: insertIndex)
        reorderGroups(orderedIDs: ids)
    }

    func deleteGroup(id: UUID) {
        guard let index = allGroupRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        let current = nextSyncTimestamp()
        let groupName = allGroupRecords[index].name

        allGroupRecords[index].deletedAt = current
        allGroupRecords[index].updatedAt = current

        var affectedTodoIDs: [UUID] = []
        for recordIndex in allRecords.indices where !allRecords[recordIndex].isDeleted && allRecords[recordIndex].groupID == id {
            allRecords[recordIndex].groupID = nil
            allRecords[recordIndex].updatedAt = current
            affectedTodoIDs.append(allRecords[recordIndex].id)
        }

        if activeGroupFilter == .group(id) {
            activeGroupFilter = .all
        }

        recordUndoAction(.deletedGroup(groupID: id, groupName: groupName, affectedTodoIDs: affectedTodoIDs))
        persistAndUpdateBadge()
    }

    func assignGroup(todoID: UUID, groupID: UUID?) {
        guard let index = allRecords.firstIndex(where: { $0.id == todoID && !$0.isDeleted }) else { return }
        let resolvedGroupID = group(for: groupID)?.id
        guard allRecords[index].groupID != resolvedGroupID else { return }

        allRecords[index].groupID = resolvedGroupID
        allRecords[index].updatedAt = nextSyncTimestamp()
        persistAndUpdateBadge()
    }

    func toggleCompletion(id: UUID) {
        guard let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        let current = nextSyncTimestamp()
        now = current
        let title = allRecords[index].title
        let previousCompletedAt = allRecords[index].completedAt

        allRecords[index].isCompleted.toggle()
        allRecords[index].updatedAt = current
        if allRecords[index].isCompleted {
            allRecords[index].completedAt = current
            notificationService.cancel(for: id)
            recordUndoAction(.completedSingle(id: id, title: title, previousCompletedAt: previousCompletedAt))
        } else {
            allRecords[index].completedAt = nil
            notificationService.schedule(for: allRecords[index])
            if case .completedSingle(let pendingID, _, _) = pendingUndoAction, pendingID == id {
                dismissUndoBanner()
            }
        }

        persistAndUpdateBadge()
    }

    func markCompleted(id: UUID) {
        guard let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        guard !allRecords[index].isCompleted else { return }
        let current = nextSyncTimestamp()
        now = current
        let title = allRecords[index].title
        let previousCompletedAt = allRecords[index].completedAt

        allRecords[index].isCompleted = true
        allRecords[index].completedAt = current
        allRecords[index].updatedAt = current
        notificationService.cancel(for: id)
        recordUndoAction(.completedSingle(id: id, title: title, previousCompletedAt: previousCompletedAt))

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
        allRecords[index].updatedAt = nextSyncTimestamp()
        persistAndUpdateBadge()
        if !allRecords[index].isCompleted && allRecords[index].reminderDate != nil {
            notificationService.schedule(for: allRecords[index])
        }
    }

    func updateReminder(id: UUID, date: Date?) {
        guard let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }) else { return }
        let current = nextSyncTimestamp()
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

    func updateTodo(id: UUID, title: String, reminderDate: Date?, groupID: UUID?) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted })
        else {
            return
        }

        let resolvedGroupID = group(for: groupID)?.id
        let existing = allRecords[index]
        guard existing.title != trimmed
            || existing.reminderDate != reminderDate
            || existing.groupID != resolvedGroupID
        else {
            return
        }

        let current = nextSyncTimestamp()
        now = current
        allRecords[index].title = trimmed
        allRecords[index].reminderDate = reminderDate
        allRecords[index].groupID = resolvedGroupID
        allRecords[index].updatedAt = current

        if reminderDate != nil, !allRecords[index].isCompleted {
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
        let current = nextSyncTimestamp()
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
        let current = nextSyncTimestamp()
        let title = allRecords[index].title

        allRecords[index].deletedAt = current
        allRecords[index].updatedAt = current

        if selectedTodoID == id {
            selectedTodoID = nil
        }
        notificationService.cancel(for: id)
        recordUndoAction(.deletedSingle(id: id, title: title))
        persistAndUpdateBadge()
    }

    func clearCompleted() {
        let completedIndices = allRecords.indices.filter {
            !allRecords[$0].isDeleted && allRecords[$0].isCompleted
        }
        guard !completedIndices.isEmpty else { return }

        let current = nextSyncTimestamp()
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
        recordUndoAction(.clearedCompleted(ids: deletedIDs))
        persistAndUpdateBadge()
    }

    func undoLastAction() {
        guard let action = pendingUndoAction else { return }
        let current = nextSyncTimestamp()
        now = current

        switch action {
        case .deletedSingle(let id, _):
            restoreDeletedTodos(ids: [id], at: current)
        case .clearedCompleted(let ids):
            restoreDeletedTodos(ids: Set(ids), at: current)
        case .completedSingle(let id, _, let previousCompletedAt):
            if let index = allRecords.firstIndex(where: { $0.id == id && !$0.isDeleted }),
               allRecords[index].isCompleted {
                allRecords[index].isCompleted = false
                allRecords[index].completedAt = previousCompletedAt
                allRecords[index].updatedAt = current
                if allRecords[index].reminderDate != nil {
                    notificationService.schedule(for: allRecords[index])
                }
            }
        case .deletedGroup(let groupID, _, let affectedTodoIDs):
            if let groupIndex = allGroupRecords.firstIndex(where: { $0.id == groupID }) {
                allGroupRecords[groupIndex].deletedAt = nil
                allGroupRecords[groupIndex].updatedAt = current
                let affectedSet = Set(affectedTodoIDs)
                for index in allRecords.indices where affectedSet.contains(allRecords[index].id) && !allRecords[index].isDeleted {
                    if allRecords[index].groupID == nil {
                        allRecords[index].groupID = groupID
                        allRecords[index].updatedAt = current
                    }
                }
            }
        }

        dismissUndoBanner()
        persistAndUpdateBadge()
    }

    func undoLastDeletion() {
        undoLastAction()
    }

    private func restoreDeletedTodos(ids: Set<UUID>, at current: Date) {
        for index in allRecords.indices where ids.contains(allRecords[index].id) {
            allRecords[index].deletedAt = nil
            allRecords[index].updatedAt = current
            if !allRecords[index].isCompleted && allRecords[index].reminderDate != nil {
                notificationService.schedule(for: allRecords[index])
            }
        }
    }

    func dismissUndoBanner() {
        undoDismissTask?.cancel()
        undoDismissTask = nil
        pendingUndoAction = nil
    }

    func updateLanguage(_ preference: AppLanguage) {
        let resolved = preference.resolved()
        guard language != resolved else { return }
        language = resolved
        recomputeDerivedState()
        notificationService.configureCategories()
        if notificationAuthStatus == .authorized {
            notificationService.syncAll(items: sortedItems)
        }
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
            notificationService.syncAll(items: sortedItems)
            updateDockBadge()
        }
    }

    func requestNotificationPermission() async {
        let status = await notificationService.requestAuthorization()
        notificationAuthStatus = status
        if status == .authorized {
            notificationService.syncAll(items: sortedItems)
            updateDockBadge()
        }
    }

    func sendTestNotification() async -> NotificationTestResult {
        let result = await notificationService.sendTestNotification(delaySeconds: 3)
        await refreshNotificationAuthStatus()
        return result
    }

    @discardableResult
    func syncOrReconnectICloud() async -> Bool {
        if isICloudSyncEnabled {
            await syncWithCloudNow()
            return true
        }
        return await setICloudSyncEnabled(true)
    }

    @discardableResult
    func setICloudSyncEnabled(_ enabled: Bool) async -> Bool {
        if enabled {
            if isICloudSyncEnabled {
                return true
            }
            if let existingTask = enableICloudTask {
                return await existingTask.value
            }

            iCloudEnableGeneration &+= 1
            let generation = iCloudEnableGeneration
            desiredICloudSyncEnabled = true

            let task = Task<Bool, Never> { @MainActor [weak self] in
                guard let self else { return false }
                defer {
                    if self.iCloudEnableGeneration == generation {
                        self.enableICloudTask = nil
                    }
                }

                self.syncState = .syncing
                let available = await self.cloudSyncService.resolveAvailability()
                guard !Task.isCancelled,
                      self.desiredICloudSyncEnabled,
                      self.iCloudEnableGeneration == generation
                else {
                    return false
                }

                guard available else {
                    self.isICloudSyncEnabled = false
                    self.syncState = .unavailable("未检测到 iCloud 容器，请确认设备已登录 Apple 账号并开启 iCloud 云盘")
                    return false
                }

                self.isICloudSyncEnabled = true
                self.cloudSyncService.startMonitoring { [weak self] in
                    Task { @MainActor [weak self] in
                        await self?.syncWithCloudNow()
                    }
                }

                await self.cloudSyncService.waitForInitialDiscovery(timeoutSeconds: 2.0)
                guard !Task.isCancelled,
                      self.isICloudSyncEnabled,
                      self.iCloudEnableGeneration == generation
                else {
                    return false
                }

                await self.syncWithCloudNow()
                return self.isICloudSyncEnabled && self.iCloudEnableGeneration == generation
            }

            enableICloudTask = task
            return await task.value
        } else {
            iCloudEnableGeneration &+= 1
            desiredICloudSyncEnabled = false
            enableICloudTask?.cancel()
            enableICloudTask = nil
            cloudPushTask?.cancel()
            cloudPushTask = nil
            placeholderTimeoutTask?.cancel()
            placeholderTimeoutTask = nil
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

        let generation = iCloudEnableGeneration
        isSyncInProgress = true
        defer {
            isSyncInProgress = false
            pendingResyncRequested = false
        }

        repeat {
            guard isICloudSyncEnabled, iCloudEnableGeneration == generation else { return }
            pendingResyncRequested = false
            syncState = .syncing

            do {
                let remoteOutcome = try await cloudSyncService.readRemoteSnapshotOutcome()
                guard isICloudSyncEnabled, iCloudEnableGeneration == generation else { return }

                let remoteSnapshot: TodoDataSnapshot?
                switch remoteOutcome {
                case .downloadingPlaceholder:
                    if pendingResyncRequested {
                        continue
                    }
                    schedulePlaceholderDownloadTimeout(generation: generation)
                    return
                case .missing:
                    placeholderTimeoutTask?.cancel()
                    placeholderTimeoutTask = nil
                    remoteSnapshot = nil
                case .available(let loaded):
                    placeholderTimeoutTask?.cancel()
                    placeholderTimeoutTask = nil
                    remoteSnapshot = loaded
                }

                let current = Date()
                let localSnapshot = TodoDataSnapshot(version: 2, items: allRecords, groups: allGroupRecords)
                let merged = TodoSyncMerger.mergeSnapshot(
                    local: localSnapshot,
                    remote: remoteSnapshot ?? TodoDataSnapshot(version: 2, items: [], groups: []),
                    now: current
                )

                if !TodoSyncMerger.snapshotsEquivalent(localSnapshot, merged) {
                    allRecords = merged.items
                    allGroupRecords = merged.groups
                    recomputeDerivedState()
                    saveLocalRecords()
                    notificationService.syncAll(items: sortedItems)
                    updateDockBadge()
                }

                let remoteNeedsWrite: Bool
                if let remoteSnapshot {
                    remoteNeedsWrite = !TodoSyncMerger.snapshotsEquivalent(remoteSnapshot, merged)
                        || cloudSyncService.hasUnresolvedRemoteConflicts
                } else {
                    // Avoid seeding an empty file before a new device discovers/downloads existing cloud records.
                    remoteNeedsWrite = !merged.items.isEmpty || !merged.groups.isEmpty
                }

                if remoteNeedsWrite {
                    try await cloudSyncService.writeRemoteSnapshot(merged)
                    guard isICloudSyncEnabled, iCloudEnableGeneration == generation else { return }
                    let currentSnapshot = TodoDataSnapshot(version: 2, items: allRecords, groups: allGroupRecords)
                    if !TodoSyncMerger.snapshotsEquivalent(currentSnapshot, merged) {
                        pendingResyncRequested = true
                    }
                }

                guard isICloudSyncEnabled, iCloudEnableGeneration == generation else { return }
                syncState = .synced(Date())
            } catch {
                guard isICloudSyncEnabled, iCloudEnableGeneration == generation else { return }
                placeholderTimeoutTask?.cancel()
                placeholderTimeoutTask = nil
                if Self.isPermissionError(error) {
                    syncState = .error("无权访问 iCloud 容器，请在系统设置中确认已允许 OhMyTodo 使用 iCloud 云盘")
                } else {
                    syncState = .error(error.localizedDescription)
                }
                pendingResyncRequested = false
            }
        } while pendingResyncRequested && isICloudSyncEnabled && iCloudEnableGeneration == generation
    }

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
        #endif
    }

    private func recomputeDerivedState() {
        let currentNow = now
        let calendar = Calendar.current
        let todayEnd = TodoSorter.endOfDay(for: currentNow, calendar: calendar)

        let liveGroups = allGroupRecords
            .filter { !$0.isDeleted }
            .sorted { lhs, rhs in
                if lhs.sortOrder != rhs.sortOrder {
                    return lhs.sortOrder < rhs.sortOrder
                }
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }

        let nextGroupsByID = Dictionary(uniqueKeysWithValues: liveGroups.map { ($0.id, $0) })
        if groups != liveGroups {
            groups = liveGroups
        }
        if groupsByID != nextGroupsByID {
            groupsByID = nextGroupsByID
        }
        if case .group(let activeID) = activeGroupFilter,
           nextGroupsByID[activeID] == nil {
            activeGroupFilter = .all
        }

        let liveItems = allRecords.filter { !$0.isDeleted }
        let sorted = TodoSorter.sort(liveItems, now: currentNow, calendar: calendar)

        var nextActive: [TodoItem] = []
        var nextCompleted: [TodoItem] = []
        var nextOverdue: [TodoItem] = []
        var nextToday: [TodoItem] = []
        var nextUpcoming: [TodoItem] = []
        var nextUndated: [TodoItem] = []
        var nextGroupCounts: [UUID: Int] = [:]
        var nextUngroupedCount = 0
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
                if let groupID = item.groupID, nextGroupsByID[groupID] != nil {
                    nextGroupCounts[groupID, default: 0] += 1
                } else {
                    nextUngroupedCount += 1
                }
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
        var nextAllActiveTimeTiers: [TodoTimeTierSection] = []
        if !nextOverdue.isEmpty {
            nextAllActiveTimeTiers.append(TodoTimeTierSection(id: "overdue", title: language.text("已逾期"), items: nextOverdue))
        }
        if !nextToday.isEmpty {
            nextAllActiveTimeTiers.append(TodoTimeTierSection(id: "today", title: language.text("今天"), items: nextToday))
        }
        if !nextUpcoming.isEmpty {
            nextAllActiveTimeTiers.append(TodoTimeTierSection(id: "upcoming", title: language.text("即将到来"), items: nextUpcoming))
        }
        if !nextUndated.isEmpty {
            nextAllActiveTimeTiers.append(TodoTimeTierSection(id: "undated", title: language.text("待安排"), items: nextUndated))
        }
        let nextBadgeCount: Int = switch badgeMode {
        case .todayAndOverdue:
            nextTodayCount
        case .allDated:
            nextDatedActive
        }
        let nextHeaderDateText = TodoSorter.formatHeaderDate(currentNow, calendar: calendar, language: language)

        if cachedTodayEnd != todayEnd { cachedTodayEnd = todayEnd }
        if headerDateText != nextHeaderDateText { headerDateText = nextHeaderDateText }
        if items != liveItems { items = liveItems }
        if sortedItems != sorted { sortedItems = sorted }
        if activeItems != nextActive { activeItems = nextActive }
        if completedSectionItems != nextCompleted { completedSectionItems = nextCompleted }
        if overdueItems != nextOverdue { overdueItems = nextOverdue }
        if todayItems != nextToday { todayItems = nextToday }
        if upcomingItems != nextUpcoming { upcomingItems = nextUpcoming }
        if undatedItems != nextUndated { undatedItems = nextUndated }
        if allActiveTimeTiers != nextAllActiveTimeTiers { allActiveTimeTiers = nextAllActiveTimeTiers }
        if groupActiveCounts != nextGroupCounts { groupActiveCounts = nextGroupCounts }
        if ungroupedActiveCount != nextUngroupedCount { ungroupedActiveCount = nextUngroupedCount }

        if activeCount != nextActive.count { activeCount = nextActive.count }
        if overdueCount != nextOverdue.count { overdueCount = nextOverdue.count }
        if todayCount != nextTodayCount { todayCount = nextTodayCount }
        if datedActiveCount != nextDatedActive { datedActiveCount = nextDatedActive }
        if completedCount != nextCompleted.count { completedCount = nextCompleted.count }
        if completedTodayCount != nextCompletedToday { completedTodayCount = nextCompletedToday }
        if badgeCount != nextBadgeCount { badgeCount = nextBadgeCount }

        recomputeFilteredViews()
    }

    private func recomputeFilteredViews() {
        let base: [TodoItem] = switch activeFilter {
        case .all:
            activeItems
        case .today:
            overdueItems + todayItems
        case .scheduled:
            overdueItems + todayItems + upcomingItems
        }

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        let nextActive: [TodoItem]
        if activeGroupFilter == .all && trimmed.isEmpty {
            nextActive = base
        } else {
            nextActive = base.filter { item in
                (activeGroupFilter == .all || matchesActiveGroupFilter(item))
                    && (trimmed.isEmpty || item.title.localizedCaseInsensitiveContains(trimmed))
            }
        }

        let currentNow = now
        let todayEnd = cachedTodayEnd
        let calendar = Calendar.current

        let completedBase: [TodoItem] = switch activeFilter {
        case .all:
            completedSectionItems
        case .today:
            completedSectionItems.filter { item in
                let completedToday = item.completedAt.map { calendar.isDate($0, inSameDayAs: currentNow) } ?? false
                let dueTodayOrOverdue = item.reminderDate.map { $0 <= todayEnd } ?? false
                return completedToday || dueTodayOrOverdue
            }
        case .scheduled:
            completedSectionItems.filter { $0.reminderDate != nil }
        }

        let nextCompleted: [TodoItem]
        if activeGroupFilter == .all && trimmed.isEmpty {
            nextCompleted = completedBase
        } else {
            nextCompleted = completedBase.filter { item in
                (activeGroupFilter == .all || matchesActiveGroupFilter(item))
                    && (trimmed.isEmpty || item.title.localizedCaseInsensitiveContains(trimmed))
            }
        }

        let nextTimeTiers = timeTierSections(from: nextActive)
        let nextGroupSections = (groupingMode == .byGroup && activeGroupFilter == .all && !nextActive.isEmpty)
            ? groupedActiveSections(from: nextActive)
            : []
        let nextCompletionBanner = computeCompletionBanner(
            trimmedSearch: trimmed,
            filteredActive: nextActive,
            filteredCompleted: nextCompleted
        )

        if displayedActiveItems != nextActive { displayedActiveItems = nextActive }
        if displayedCompletedItems != nextCompleted { displayedCompletedItems = nextCompleted }
        if displayedTimeTiers != nextTimeTiers { displayedTimeTiers = nextTimeTiers }
        if displayedGroupSections != nextGroupSections { displayedGroupSections = nextGroupSections }
        if completionBanner != nextCompletionBanner { completionBanner = nextCompletionBanner }
    }

    private func schedulePlaceholderDownloadTimeout(generation: UInt64) {
        placeholderTimeoutTask?.cancel()
        let timeout = placeholderTimeoutSeconds
        placeholderTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled,
                  let self,
                  self.isICloudSyncEnabled,
                  self.iCloudEnableGeneration == generation,
                  !self.isSyncInProgress,
                  self.syncState == .syncing
            else {
                return
            }
            if let outcome = try? await self.cloudSyncService.readRemoteSnapshotOutcome() {
                guard !Task.isCancelled,
                      self.isICloudSyncEnabled,
                      self.iCloudEnableGeneration == generation
                else {
                    return
                }
                switch outcome {
                case .downloadingPlaceholder:
                    self.syncState = .unavailable("正在等待 iCloud 下载云端数据，请检查网络连接")
                case .missing, .available:
                    await self.syncWithCloudNow()
                }
            }
        }
    }

    private func computeCompletionBanner(
        trimmedSearch: String,
        filteredActive: [TodoItem],
        filteredCompleted: [TodoItem]
    ) -> TodoCompletionBanner? {
        guard trimmedSearch.isEmpty, filteredActive.isEmpty, !filteredCompleted.isEmpty else {
            return nil
        }

        let scopedGroupName: String? = switch activeGroupFilter {
        case .all:
            nil
        case .group(let groupID):
            group(for: groupID)?.name ?? language.text("未分组")
        case .ungrouped:
            language.text("未分组")
        }

        if let scopedGroupName {
            switch activeFilter {
            case .all:
                return TodoCompletionBanner(
                    title: language.text("「%@」已全部完成", scopedGroupName),
                    subtitle: language.text("该分组已完成 %lld 项待办", filteredCompleted.count)
                )
            case .today:
                return TodoCompletionBanner(
                    title: language.text("「%@」今日已全部完成", scopedGroupName),
                    subtitle: language.text("该分组今日已完成 %lld 项待办", filteredCompleted.count)
                )
            case .scheduled:
                return TodoCompletionBanner(
                    title: language.text("「%@」日程已全部完成", scopedGroupName),
                    subtitle: language.text("该分组已完成 %lld 项日程待办", filteredCompleted.count)
                )
            }
        }

        switch activeFilter {
        case .all:
            return TodoCompletionBanner(
                title: language.text("全部搞定"),
                subtitle: language.text("已完成 %lld 项待办，享受片刻轻松", completedCount)
            )
        case .today:
            return TodoCompletionBanner(
                title: language.text("今日待办已全部完成"),
                subtitle: language.text("今日已完成 %lld 项待办", filteredCompleted.count)
            )
        case .scheduled:
            return TodoCompletionBanner(
                title: language.text("日程待办已全部完成"),
                subtitle: language.text("已完成 %lld 项日程待办", filteredCompleted.count)
            )
        }
    }

    private func recordUndoAction(_ action: UndoableAction) {
        undoDismissTask?.cancel()
        pendingUndoAction = action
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
        let snapshot = TodoDataSnapshot(version: 2, items: self.allRecords, groups: self.allGroupRecords)

        if !persistAsync {
            do {
                try persistence.saveSnapshot(snapshot)
            } catch {
                Self.logger.error("Failed saving local todos: \(error.localizedDescription, privacy: .public)")
            }
            return
        }

        if immediate {
            persistenceQueue.sync {
                do {
                    try persistence.saveSnapshot(snapshot)
                } catch {
                    Self.logger.error("Failed saving local todos: \(error.localizedDescription, privacy: .public)")
                }
            }
            return
        }

        persistenceQueue.async {
            do {
                try persistence.saveSnapshot(snapshot)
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
