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
    @MainActor private var latestRequestedCount: Int = 0
    @MainActor private var badgeUpdateTask: Task<Void, Never>?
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
        latestRequestedCount = clamped
        guard badgeUpdateTask == nil else { return }

        badgeUpdateTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.badgeUpdateTask = nil }

            let center = UNUserNotificationCenter.current()
            var appliedCount: Int?

            while !Task.isCancelled {
                let target = self.latestRequestedCount
                if appliedCount == target {
                    break
                }
                let settings = await center.notificationSettings()
                switch settings.authorizationStatus {
                case .authorized, .provisional, .ephemeral:
                    break
                default:
                    return
                }
                let latest = self.latestRequestedCount
                do {
                    try await center.setBadgeCount(latest)
                    appliedCount = latest
                } catch {
                    Self.logger.error("Failed updating iOS badge count: \(error.localizedDescription, privacy: .public)")
                    return
                }
            }
        }
        #endif
    }
}

/// Backwards-compatible alias for macOS callers.
typealias SystemDockBadgeService = SystemAppBadgeService
