// The one keyboard shortcut, ⌃⌥N, through Carbon's RegisterEventHotKey: no Accessibility or Input Monitoring needed.

import Carbon.HIToolbox
import Foundation

@MainActor
final class Hotkey {
    private var ref: EventHotKeyRef?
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
    func set(on: Bool) -> Bool {
        if !on {
            if let ref { UnregisterEventHotKey(ref) }
            ref = nil
            return true
        }
        guard ref == nil else { return true }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { Hotkey.current?.action() } }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        var made: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        guard RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &made) == noErr, let made else { return false }
        ref = made
        return true
    }
}
