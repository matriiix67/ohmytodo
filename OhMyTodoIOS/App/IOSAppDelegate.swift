import Foundation
import UIKit
import UserNotifications

/// UIKit delegate handling interactive local notification actions and iCloud startup on iOS.
@MainActor
final class IOSAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static weak var sharedStore: TodoStore?
    static weak var sharedSettings: AppSettings?

    weak var store: TodoStore?

    private var resolvedStore: TodoStore? {
        store ?? Self.sharedStore
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        guard !RuntimeEnvironment.isRunningTests else { return true }

        if Self.sharedSettings?.iCloudSyncEnabled == true {
            Task { @MainActor in
                if let store = self.resolvedStore, !store.isICloudSyncEnabled {
                    _ = await store.setICloudSyncEnabled(true)
                }
            }
        }

        if Bundle.main.bundleURL.pathExtension == "app",
           Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }

        return true
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        await MainActor.run {
            self.resolvedStore?.refreshNow()
        }
        return [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        let isTest = userInfo["isTest"] as? Bool ?? false
        let rawTodoId = userInfo["todoId"] as? String
        let actionIdentifier = response.actionIdentifier

        await MainActor.run {
            if isTest {
                return
            }

            guard let rawTodoId, let todoId = UUID(uuidString: rawTodoId) else {
                self.resolvedStore?.refreshNow()
                return
            }

            switch actionIdentifier {
            case SystemNotificationService.completeActionIdentifier:
                self.resolvedStore?.markCompleted(id: todoId)
            case SystemNotificationService.snoozeActionIdentifier:
                self.resolvedStore?.snooze(id: todoId, minutes: 10)
            case UNNotificationDefaultActionIdentifier:
                self.resolvedStore?.selectedTodoID = todoId
                self.resolvedStore?.refreshNow()
            default:
                self.resolvedStore?.refreshNow()
            }
        }
    }
}
