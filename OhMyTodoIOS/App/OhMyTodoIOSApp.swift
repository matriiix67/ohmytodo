import SwiftUI

@main
struct OhMyTodoIOSApp: App {
    @UIApplicationDelegateAdaptor(IOSAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: TodoStore
    @State private var settings: AppSettings

    init() {
        if RuntimeEnvironment.isRunningTests {
            let tempURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("ohmytodo-ios-testhost-\(UUID().uuidString).json")
            let testDefaults = UserDefaults(suiteName: "com.ohmytodo.ios.testhost") ?? .standard
            _store = State(initialValue: TodoStore(
                persistence: JSONTodoPersistence(fileURL: tempURL),
                notificationService: IOSNoOpNotificationService(),
                dockBadgeService: IOSNoOpBadgeService(),
                cloudSyncService: IOSNoOpCloudSyncService(),
                userDefaults: testDefaults,
                autoStart: false
            ))
            _settings = State(initialValue: AppSettings(
                userDefaults: testDefaults,
                applySystemAppearance: false
            ))
        } else {
            let createdStore = TodoStore()
            let createdSettings = AppSettings()
            IOSAppDelegate.sharedStore = createdStore
            IOSAppDelegate.sharedSettings = createdSettings
            _store = State(initialValue: createdStore)
            _settings = State(initialValue: createdSettings)
        }
    }

    var body: some Scene {
        WindowGroup {
            IOSMainView(store: store, settings: settings)
                .preferredColorScheme(settings.appearanceMode.colorScheme)
                .tint(settings.accentColor)
                .onAppear {
                    appDelegate.store = store
                }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard !RuntimeEnvironment.isRunningTests else { return }
            switch newPhase {
            case .active:
                store.refreshNow()
                Task {
                    await store.refreshNotificationAuthStatus()
                    if settings.iCloudSyncEnabled {
                        if !store.isICloudSyncEnabled {
                            _ = await store.setICloudSyncEnabled(true)
                        } else {
                            await store.syncWithCloudNow()
                        }
                    }
                }
            case .background:
                store.flushPendingSave()
            default:
                break
            }
        }
    }
}

private final class IOSNoOpNotificationService: NotificationServiceProtocol, @unchecked Sendable {
    @MainActor func configureCategories() {}
    @MainActor func requestAuthorization() async -> NotificationAuthStatus { .notDetermined }
    @MainActor func currentAuthorizationStatus() async -> NotificationAuthStatus { .notDetermined }
    @MainActor func schedule(for item: TodoItem) {}
    @MainActor func cancel(for id: UUID) {}
    @MainActor func syncAll(items: [TodoItem]) {}
    @MainActor func sendTestNotification(delaySeconds: TimeInterval) async -> NotificationTestResult { .scheduled }
}

private final class IOSNoOpBadgeService: AppBadgeServiceProtocol, @unchecked Sendable {
    @MainActor func updateBadge(count: Int) {}
}

private final class IOSNoOpCloudSyncService: CloudSyncServiceProtocol, @unchecked Sendable {
    var isAvailable: Bool { false }
    var syncDirectoryURL: URL? { nil }
    var syncFileURL: URL? { nil }
    func readRemoteRecords() async throws -> [TodoItem]? { nil }
    func writeRemoteRecords(_ records: [TodoItem]) async throws {}
    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void) {}
    @MainActor func stopMonitoring() {}
}
