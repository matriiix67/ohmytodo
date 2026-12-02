import AppKit
import Foundation
import UserNotifications

/// AppKit delegate managing Dock reopen, persistent background life, and notification responses.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static weak var sharedStore: TodoStore?
    static weak var sharedSettings: AppSettings?

    weak var store: TodoStore?
    var openMainWindowAction: (@MainActor () -> Void)?

    private var resolvedStore: TodoStore? {
        store ?? Self.sharedStore
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !RuntimeEnvironment.isRunningTests else { return }

        Self.sharedSettings?.syncNSAppearance()

        if Self.sharedSettings?.iCloudSyncEnabled == true {
            Task { @MainActor in
                if let store = self.resolvedStore, !store.isICloudSyncEnabled {
                    _ = await store.setICloudSyncEnabled(true)
                }
            }
        }

        guard Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.bundleIdentifier != nil
        else {
            return
        }
        UNUserNotificationCenter.current().delegate = self
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        resolvedStore?.flushPendingSave()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openMainWindowAction?()
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func summonMainWindow() {
        openMainWindowAction?()
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        await MainActor.run {
            self.resolvedStore?.refreshNow()
            NSApp.requestUserAttention(.informationalRequest)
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
                if actionIdentifier == UNNotificationDefaultActionIdentifier {
                    self.summonMainWindow()
                }
                return
            }

            guard let rawTodoId, let todoId = UUID(uuidString: rawTodoId) else {
                self.summonMainWindow()
                return
            }

            switch actionIdentifier {
            case SystemNotificationService.completeActionIdentifier:
                self.resolvedStore?.markCompleted(id: todoId)
            case SystemNotificationService.snoozeActionIdentifier:
                self.resolvedStore?.snooze(id: todoId, minutes: 10)
            case UNNotificationDefaultActionIdentifier:
                self.resolvedStore?.selectedTodoID = todoId
                self.summonMainWindow()
            default:
                self.resolvedStore?.refreshNow()
            }
        }
    }
}
