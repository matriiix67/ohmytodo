import AppKit
import Foundation

/// Dock tile badge updating abstraction.
protocol DockBadgeServiceProtocol: AnyObject, Sendable {
    @MainActor func updateBadge(count: Int)
}

/// Updates the macOS Dock icon's red badge label via NSApplication.
final class SystemDockBadgeService: DockBadgeServiceProtocol, @unchecked Sendable {
    @MainActor
    func updateBadge(count: Int) {
        NSApplication.shared.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        NSApplication.shared.dockTile.display()
    }
}
