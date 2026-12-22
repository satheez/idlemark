import Carbon.HIToolbox
import Foundation

/// ⌃⌥⌘F opens Free Up Memory from any app. Off unless switched on in Settings, because a shortcut that works
/// everywhere takes those keys away from every other app.
@MainActor
enum GlobalShortcut {
    static let display = "⌃⌥⌘F"

    private static var hotKey: EventHotKeyRef?
    private static var handler: EventHandlerRef?

    static func update() {
        Prefs.globalShortcut ? register() : unregister()
    }

    private static func register() {
        guard hotKey == nil else { return }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { WindowOpener.showFreeUp() } }
                return noErr
            }, 1, &type, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x4944_4C4D), id: 1) // 'IDLM'
        RegisterEventHotKey(
            UInt32(kVK_ANSI_F), UInt32(cmdKey | optionKey | controlKey), id, GetApplicationEventTarget(), 0, &hotKey)
    }

    private static func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }
}
