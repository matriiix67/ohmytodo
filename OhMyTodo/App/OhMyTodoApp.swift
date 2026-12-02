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
                Button("编辑选中待办") {
                    store.requestEditSelected()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(store.selectedTodoID == nil)

                Button("修改提醒时间") {
                    store.requestDatePickerSelected()
                }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(store.selectedTodoID == nil)

                Button("切换完成状态") {
                    if let selectedID = store.selectedTodoID {
                        store.toggleCompletion(id: selectedID)
                    }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(store.selectedTodoID == nil)

                Button("删除选中待办") {
                    if let selectedID = store.selectedTodoID {
                        store.deleteTodo(id: selectedID)
                    }
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(store.selectedTodoID == nil)

                Divider()

                Button("撤销上次删除") {
                    store.undoLastDeletion()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(store.undoBannerMessage == nil)
            }
            CommandMenu("列表") {
                Button("搜索待办") {
                    store.requestSearchFocus()
                }
                .keyboardShortcut("f", modifiers: .command)

                Divider()

                Button("全部待办") {
                    store.activeFilter = .all
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("今日聚焦") {
                    store.activeFilter = .today
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("日程安排") {
                    store.activeFilter = .scheduled
                }
                .keyboardShortcut("3", modifiers: .command)

                Divider()

                Button("展开/折叠已完成") {
                    store.requestToggleCompletedSection()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])

                Button("切换窗口置顶") {
                    settings.alwaysOnTop.toggle()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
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
