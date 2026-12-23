// The one keyboard shortcut, ⌃⌥N unless you change it, through Carbon's RegisterEventHotKey: no Accessibility or Input Monitoring needed.

import Carbon.HIToolbox
import Foundation

@MainActor
final class Hotkey {
    private var ref: EventHotKeyRef?
    private var held: Shortcut?
    private var handler: EventHandlerRef?
    private let action: @MainActor () -> Void
    nonisolated(unsafe) private static var current: Hotkey?
    private static let signature = OSType(0x4E53_494C) // 'NSIL'

    init(action: @escaping @MainActor () -> Void) {
        self.action = action
        Hotkey.current = self
    }

    /// Returns false if another app already has the shortcut.
    @discardableResult
    func set(_ shortcut: Shortcut?) -> Bool {
        if shortcut == held { return true }
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        held = nil
        guard let shortcut else { return true }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { Hotkey.current?.action() } }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        var made: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        guard RegisterEventHotKey(shortcut.key, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &made) == noErr, let made else { return false }
        ref = made
        held = shortcut
        return true
    }
}
