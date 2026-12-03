import Carbon
import Foundation
import os

/// Registers a global Option+Space hotkey to summon the OhMyTodo window.
@MainActor
final class GlobalHotKeyManager {
    static let shared = GlobalHotKeyManager()
    private static let logger = Logger(subsystem: "com.ohmytodo.app", category: "HotKey")

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var action: (@MainActor () -> Void)?

    private init() {}

    func registerOptionSpace(action: @escaping @MainActor () -> Void) {
        guard !RuntimeEnvironment.isRunningTests else { return }
        self.action = action

        guard hotKeyRef == nil else { return }
        if let existingHandler = eventHandlerRef {
            RemoveEventHandler(existingHandler)
            self.eventHandlerRef = nil
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    manager.handleHotKeyPressed()
                }
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )

        guard handlerStatus == noErr else {
            Self.logger.error("Failed to install hotkey event handler (OSStatus: \(handlerStatus))")
            return
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x4F4D5444), id: 1) // 'OMTD'
        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if registerStatus != noErr {
            Self.logger.error("Failed to register Option+Space hotkey (OSStatus: \(registerStatus))")
            if let installedHandler = eventHandlerRef {
                RemoveEventHandler(installedHandler)
                self.eventHandlerRef = nil
            }
        }
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
        action = nil
    }

    private func handleHotKeyPressed() {
        action?()
    }
}
