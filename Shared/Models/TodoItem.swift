import Foundation

/// Curated color palette for custom todo groups.
enum TodoGroupColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case blue
    case indigo
    case teal
    case green
    case orange
    case pink
    case red
    case gray

    var id: String { rawValue }

    var label: String {
        switch self {
        case .blue: return "蓝色"
        case .indigo: return "靛紫"
        case .teal: return "青色"
        case .green: return "绿色"
        case .orange: return "橙色"
        case .pink: return "粉色"
        case .red: return "红色"
        case .gray: return "石墨"
        }
    }
}

/// Custom user-defined todo group synced across macOS and iOS with tombstone support.
struct TodoGroup: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    var name: String
    var color: TodoGroupColor
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?

    var isDeleted: Bool {
        deletedAt != nil
    }

    init(
        id: UUID = UUID(),
        name: String,
        color: TodoGroupColor = .blue,
        sortOrder: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.deletedAt = deletedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case color
        case sortOrder
        case createdAt
        case updatedAt
        case deletedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        color = try container.decodeIfPresent(TodoGroupColor.self, forKey: .color) ?? .blue
        sortOrder = try container.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        let fallbackNow = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970 * 1000.0) / 1000.0)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? fallbackNow
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
    }
}

/// Versioned snapshot storing both todos and custom groups for local JSON and iCloud sync.
struct TodoDataSnapshot: Codable, Equatable, Sendable {
    var version: Int = 2
    var items: [TodoItem]
    var groups: [TodoGroup]

    init(
        version: Int = 2,
        items: [TodoItem] = [],
        groups: [TodoGroup] = []
    ) {
        self.version = version
        self.items = items
        self.groups = groups
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case items
        case groups
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 2
        items = try container.decodeIfPresent([TodoItem].self, forKey: .items) ?? []
        groups = try container.decodeIfPresent([TodoGroup].self, forKey: .groups) ?? []
    }
}

/// A single todo item with optional reminder timestamp, optional group assignment, and sync tombstone metadata.
struct TodoItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    var reminderDate: Date?
    var groupID: UUID?
    var createdAt: Date
    var completedAt: Date?
    var updatedAt: Date
    var deletedAt: Date?

    var isDeleted: Bool {
        deletedAt != nil
    }

    init(
        id: UUID = UUID(),
        title: String,
        isCompleted: Bool = false,
        reminderDate: Date? = nil,
        groupID: UUID? = nil,
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        updatedAt: Date? = nil,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.reminderDate = reminderDate
        self.groupID = groupID
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.updatedAt = updatedAt ?? completedAt ?? createdAt
        self.deletedAt = deletedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case isCompleted
        case reminderDate
        case groupID
        case createdAt
        case completedAt
        case updatedAt
        case deletedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        isCompleted = try container.decode(Bool.self, forKey: .isCompleted)
        reminderDate = try container.decodeIfPresent(Date.self, forKey: .reminderDate)
        groupID = try container.decodeIfPresent(UUID.self, forKey: .groupID)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        let fallbackUpdatedAt = completedAt ?? createdAt
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? fallbackUpdatedAt
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
    }
}

/// Strategy used to compute the Dock and Menu Bar badge number.
enum BadgeCountMode: String, Codable, CaseIterable, Sendable {
    case todayAndOverdue
    case allDated

    var displayLabel: String {
        switch self {
        case .todayAndOverdue:
            return "今日及逾期"
        case .allDated:
            return "全部已设日期"
        }
    }

    var helpDescription: String {
        switch self {
        case .todayAndOverdue:
            return "仅统计今天 23:59 前到期（含已逾期）的未完成待办"
        case .allDated:
            return "统计所有已设定提醒日期的未完成待办"
        }
    }

    var toggled: BadgeCountMode {
        switch self {
        case .todayAndOverdue:
            return .allDated
        case .allDated:
            return .todayAndOverdue
        }
    }
}

/// Visual state for displaying an item's reminder pill.
enum ReminderVisualState: Equatable, Sendable {
    case none
    case overdue
    case dueToday
    case upcoming
    case completedWithDate
}

/// Primary list filter in the main window.
enum TodoFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case today
    case scheduled

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "全部"
        case .today: return "今日"
        case .scheduled: return "日程"
        }
    }

    var symbolName: String {
        switch self {
        case .all: return "tray.full"
        case .today: return "sun.max"
        case .scheduled: return "calendar"
        }
    }
}

/// Group filter selected in the top bar.
enum TodoGroupFilter: Hashable, Sendable {
    case all
    case ungrouped
    case group(UUID)
}

/// Primary organization mode for the active todo list.
enum TodoGroupingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case byTime
    case byGroup

    var id: String { rawValue }

    var label: String {
        switch self {
        case .byTime: return "按时间"
        case .byGroup: return "按分组"
        }
    }

    var symbolName: String {
        switch self {
        case .byTime: return "clock"
        case .byGroup: return "folder"
        }
    }
}

/// Runtime detection helpers to prevent test host side effects.
enum RuntimeEnvironment {
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }
}

/// Namespace-prefixed drag-and-drop payload encoding for todo items and groups.
enum TodoDragPayload {
    private static let todoPrefix = "ohmytodo:todo:"
    private static let groupPrefix = "ohmytodo:group:"

    static func todo(_ id: UUID) -> String {
        todoPrefix + id.uuidString
    }

    static func group(_ id: UUID) -> String {
        groupPrefix + id.uuidString
    }

    static func parseTodoID(from string: String) -> UUID? {
        guard string.hasPrefix(todoPrefix) else { return nil }
        return UUID(uuidString: String(string.dropFirst(todoPrefix.count)))
    }

    static func parseGroupID(from string: String) -> UUID? {
        guard string.hasPrefix(groupPrefix) else { return nil }
        return UUID(uuidString: String(string.dropFirst(groupPrefix.count)))
    }
}
