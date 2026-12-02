import Foundation
#if os(macOS)
import AppKit
#elseif os(iOS)
import os
import UserNotifications
#endif

/// Cross-platform app icon badge updating abstraction.
protocol AppBadgeServiceProtocol: AnyObject, Sendable {
    @MainActor func updateBadge(count: Int)
}

/// Backwards-compatible alias for macOS callers and unit tests.
typealias DockBadgeServiceProtocol = AppBadgeServiceProtocol

/// Updates the macOS Dock tile badge or iOS Home Screen icon badge.
final class SystemAppBadgeService: AppBadgeServiceProtocol, @unchecked Sendable {
    #if os(iOS)
    private static let logger = Logger(subsystem: "com.ohmytodo.app", category: "AppBadge")
    #endif

    @MainActor
    func updateBadge(count: Int) {
        let clamped = max(0, count)
        #if os(macOS)
        NSApplication.shared.dockTile.badgeLabel = clamped > 0 ? "\(clamped)" : nil
        NSApplication.shared.dockTile.display()
        #elseif os(iOS)
        guard Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.bundleIdentifier != nil
        else {
            return
        }
        Task {
            do {
                try await UNUserNotificationCenter.current().setBadgeCount(clamped)
            } catch {
                Self.logger.error("Failed updating iOS badge count: \(error.localizedDescription, privacy: .public)")
            }
        }
        #endif
    }
}

/// Backwards-compatible alias for macOS callers.
typealias SystemDockBadgeService = SystemAppBadgeService
