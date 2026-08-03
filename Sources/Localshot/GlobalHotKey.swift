import Carbon

/// Single-instance by design: the Carbon callback is a C function pointer that
/// cannot capture context, so the action is reached through type storage. A
/// second live instance would take over the first one's action.
final class GlobalHotKey: @unchecked Sendable {
    nonisolated(unsafe) private static var action: (@MainActor () -> Void)?

    private var hotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?

    @MainActor
    init(keyCode: UInt32, modifiers: UInt32, action: @escaping @MainActor () -> Void) {
        Self.action = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ -> OSStatus in
                Task { @MainActor in
                    GlobalHotKey.action?()
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &eventHandler
        )

        let identifier = EventHotKeyID(signature: OSType(0x4C534854), id: 1) // LSHT
        RegisterEventHotKey(
            keyCode,
            modifiers,
            identifier,
            GetApplicationEventTarget(),
            0,
            &hotKey
        )
    }

    deinit {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
        // Drop the action too, or it outlives this instance along with
        // everything it captured.
        Self.action = nil
    }
}
