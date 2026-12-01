import AppKit
import SwiftUI

@main
struct OhMyTodoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: TodoStore
    @State private var settings: AppSettings

    init() {
        if RuntimeEnvironment.isRunningTests {
            let tempURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("ohmytodo-testhost-\(UUID().uuidString).json")
            let testDefaults = UserDefaults(suiteName: "com.ohmytodo.testhost") ?? .standard
            _store = State(initialValue: TodoStore(
                persistence: JSONTodoPersistence(fileURL: tempURL),
                notificationService: NoOpNotificationService(),
                dockBadgeService: NoOpDockBadgeService(),
                cloudSyncService: NoOpCloudSyncService(),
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
            AppDelegate.sharedStore = createdStore
            AppDelegate.sharedSettings = createdSettings
            _store = State(initialValue: createdStore)
            _settings = State(initialValue: createdSettings)
        }
    }

    var body: some Scene {
        Window("OhMyTodo", id: "main") {
            MainWindowView(store: store, settings: settings, appDelegate: appDelegate)
                .preferredColorScheme(settings.appearanceMode.colorScheme)
                .tint(settings.accentColor)
                .onAppear {
                    appDelegate.store = store
                }
        }
        .defaultSize(width: 480, height: 640)
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建待办") {
                    store.requestQuickAddFocus()
                }
                .keyboardShortcut("n", modifiers: .command)
            }
            CommandGroup(after: .pasteboard) {
                Button("删除选中待办") {
                    if let selectedID = store.selectedTodoID {
                        store.deleteTodo(id: selectedID)
                    }
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(store.selectedTodoID == nil)
            }
        }

        Settings {
            SettingsView(settings: settings, store: store)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)

        MenuBarExtra(isInserted: $settings.showMenuBarIcon) {
            MenuBarPopoverView(store: store, settings: settings, appDelegate: appDelegate)
                .preferredColorScheme(settings.appearanceMode.colorScheme)
                .tint(settings.accentColor)
                .onAppear {
                    appDelegate.store = store
                }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "checkmark.circle.fill")
                if store.badgeCount > 0 {
                    Text("\(store.badgeCount)")
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

private final class NoOpNotificationService: NotificationServiceProtocol, @unchecked Sendable {
    @MainActor func configureCategories() {}
    @MainActor func requestAuthorization() async -> NotificationAuthStatus { .notDetermined }
    @MainActor func currentAuthorizationStatus() async -> NotificationAuthStatus { .notDetermined }
    @MainActor func schedule(for item: TodoItem) {}
    @MainActor func cancel(for id: UUID) {}
    @MainActor func syncAll(items: [TodoItem]) {}
    @MainActor func sendTestNotification(delaySeconds: TimeInterval) async -> NotificationTestResult { .scheduled }
}

private final class NoOpDockBadgeService: DockBadgeServiceProtocol, @unchecked Sendable {
    @MainActor func updateBadge(count: Int) {}
}

private final class NoOpCloudSyncService: CloudSyncServiceProtocol, @unchecked Sendable {
    var isAvailable: Bool { false }
    var syncDirectoryURL: URL? { nil }
    var syncFileURL: URL? { nil }
    func readRemoteRecords() async throws -> [TodoItem]? { nil }
    func writeRemoteRecords(_ records: [TodoItem]) async throws {}
    @MainActor func startMonitoring(onRemoteChange: @escaping @MainActor () -> Void) {}
    @MainActor func stopMonitoring() {}
}
