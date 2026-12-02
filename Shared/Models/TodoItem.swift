import Foundation

/// A single todo item with optional reminder timestamp and sync tombstone metadata.
struct TodoItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    var reminderDate: Date?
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
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        updatedAt: Date? = nil,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.reminderDate = reminderDate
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

/// Runtime detection helpers to prevent test host side effects.
enum RuntimeEnvironment {
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }
}
