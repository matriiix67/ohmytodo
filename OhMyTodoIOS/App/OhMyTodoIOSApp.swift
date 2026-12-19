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
                notificationService: NoOpNotificationService(),
                dockBadgeService: NoOpAppBadgeService(),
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
            IOSAppDelegate.sharedStore = createdStore
            IOSAppDelegate.sharedSettings = createdSettings
            _store = State(initialValue: createdStore)
            _settings = State(initialValue: createdSettings)
        }
    }

    var body: some Scene {
        WindowGroup {
            IOSMainView(store: store, settings: settings)
                .environment(\.locale, settings.language.locale)
                .preferredColorScheme(settings.appearanceMode.colorScheme)
                .tint(settings.accentColor)
                .onAppear {
                    appDelegate.store = store
                }
        }
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            guard !RuntimeEnvironment.isRunningTests else { return }
            switch newPhase {
            case .active:
                store.refreshNow()
                Task {
                    await store.refreshNotificationAuthStatus()
                    if settings.iCloudSyncEnabled {
                        await store.syncOrReconnectICloud()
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
