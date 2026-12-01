import Foundation
import os
import UserNotifications

/// Normalized notification permission status.
enum NotificationAuthStatus: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
}

/// Outcome of scheduling a manual test notification.
enum NotificationTestResult: Equatable, Sendable {
    case scheduled
    case permissionDenied
    case failed(String)
}

/// Local notification scheduling interface.
protocol NotificationServiceProtocol: AnyObject, Sendable {
    @MainActor func configureCategories()
    @MainActor func requestAuthorization() async -> NotificationAuthStatus
    @MainActor func currentAuthorizationStatus() async -> NotificationAuthStatus
    @MainActor func schedule(for item: TodoItem)
    @MainActor func cancel(for id: UUID)
    @MainActor func syncAll(items: [TodoItem])
    @MainActor func sendTestNotification(delaySeconds: TimeInterval) async -> NotificationTestResult
}

/// System UNUserNotificationCenter implementation with safe bundle guards.
final class SystemNotificationService: NotificationServiceProtocol, @unchecked Sendable {
    static let categoryIdentifier = "TODO_REMINDER"
    static let completeActionIdentifier = "COMPLETE_TODO"
    static let snoozeActionIdentifier = "SNOOZE_10M"
    private static let testIdentifier = "ohmytodo-test-notification"
    private static let todoPrefix = "todo-"
    private static let logger = Logger(subsystem: "com.ohmytodo.app", category: "Notifications")

    private var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    private func notificationIdentifier(for id: UUID) -> String {
        "\(Self.todoPrefix)\(id.uuidString)"
    }

    @MainActor
    func configureCategories() {
        guard isBundledApp else { return }

        let completeAction = UNNotificationAction(
            identifier: Self.completeActionIdentifier,
            title: "标记完成",
            options: []
        )
        let snoozeAction = UNNotificationAction(
            identifier: Self.snoozeActionIdentifier,
            title: "推迟 10 分钟",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [completeAction, snoozeAction],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    @MainActor
    func requestAuthorization() async -> NotificationAuthStatus {
        guard isBundledApp else { return .notDetermined }

        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            )
            return granted ? .authorized : .denied
        } catch {
            Self.logger.error("Failed to request notification authorization: \(error.localizedDescription, privacy: .public)")
            return await currentAuthorizationStatus()
        }
    }

    @MainActor
    func currentAuthorizationStatus() async -> NotificationAuthStatus {
        guard isBundledApp else { return .notDetermined }

        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized, .provisional, .ephemeral:
            return .authorized
        @unknown default:
            return .notDetermined
        }
    }

    @MainActor
    func schedule(for item: TodoItem) {
        guard isBundledApp else { return }

        let identifier = notificationIdentifier(for: item.id)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])

        guard let request = makeRequest(for: item, now: Date()) else {
            return
        }

        center.add(request) { error in
            if let error {
                Self.logger.error("Failed to schedule notification \(identifier, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    @MainActor
    func cancel(for id: UUID) {
        guard isBundledApp else { return }
        let identifier = notificationIdentifier(for: id)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    @MainActor
    func syncAll(items: [TodoItem]) {
        guard isBundledApp else { return }
        let snapshot = items

        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let now = Date()
            let desiredRequests = snapshot.compactMap { makeRequest(for: $0, now: now) }
            let desiredIDs = Set(desiredRequests.map(\.identifier))

            let pending = await center.pendingNotificationRequests()
            let obsoleteIDs = pending
                .map(\.identifier)
                .filter { $0.hasPrefix(Self.todoPrefix) && !desiredIDs.contains($0) }

            if !obsoleteIDs.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: obsoleteIDs)
            }

            for request in desiredRequests {
                do {
                    try await center.add(request)
                } catch {
                    Self.logger.error("Failed to sync notification \(request.identifier, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    @MainActor
    func sendTestNotification(delaySeconds: TimeInterval) async -> NotificationTestResult {
        guard isBundledApp else {
            return .failed("当前非 .app 运行环境")
        }

        configureCategories()

        var status = await currentAuthorizationStatus()
        if status == .notDetermined {
            status = await requestAuthorization()
        }
        guard status == .authorized else {
            return .permissionDenied
        }

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.testIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.testIdentifier])

        let content = UNMutableNotificationContent()
        content.title = "OhMyTodo 测试提醒"
        content.body = "通知功能已就绪！展开横幅可测试「标记完成 / 推迟 10 分钟」按钮。"
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = ["isTest": true]

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, delaySeconds), repeats: false)
        let request = UNNotificationRequest(identifier: Self.testIdentifier, content: content, trigger: trigger)

        do {
            try await center.add(request)
            return .scheduled
        } catch {
            Self.logger.error("Failed to schedule test notification: \(error.localizedDescription, privacy: .public)")
            return .failed(error.localizedDescription)
        }
    }

    private func makeRequest(for item: TodoItem, now: Date) -> UNNotificationRequest? {
        guard !item.isCompleted,
              let reminderDate = item.reminderDate,
              reminderDate > now
        else {
            return nil
        }

        let identifier = notificationIdentifier(for: item.id)
        let content = UNMutableNotificationContent()
        content.title = "OhMyTodo 提醒"
        content.body = item.title
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = ["todoId": item.id.uuidString]
        // Do not set content.badge so Dock badge count remains solely driven by DockBadgeService.

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: reminderDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }
}
