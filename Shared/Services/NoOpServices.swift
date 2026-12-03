import Foundation

/// Inert notification service used in test hosts to avoid system permission dialogs or pending alerts.
final class NoOpNotificationService: NotificationServiceProtocol, @unchecked Sendable {
    @MainActor func configureCategories() {}
    @MainActor func requestAuthorization() async -> NotificationAuthStatus { .notDetermined }
    @MainActor func currentAuthorizationStatus() async -> NotificationAuthStatus { .notDetermined }
    @MainActor func schedule(for item: TodoItem) {}
    @MainActor func cancel(for id: UUID) {}
    @MainActor func syncAll(items: [TodoItem]) {}
    @MainActor func sendTestNotification(delaySeconds: TimeInterval) async -> NotificationTestResult { .scheduled }
}

/// Inert app badge service used in test hosts.
final class NoOpAppBadgeService: AppBadgeServiceProtocol, @unchecked Sendable {
    @MainActor func updateBadge(count: Int) {}
}

/// Backwards-compatible alias for macOS callers.
typealias NoOpDockBadgeService = NoOpAppBadgeService

/// Inert cloud sync service used in test hosts.
final class NoOpCloudSyncService: CloudSyncServiceProtocol, @unchecked Sendable {
    var isAvailable: Bool { false }
    var syncDirectoryURL: URL? { nil }
    var syncFileURL: URL? { nil }
    func readRemoteRecords() async throws -> [TodoItem]? { nil }
    func writeRemoteRecords(_ records: [TodoItem]) async throws {}
    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void) {}
    @MainActor func stopMonitoring() {}
}
