import Carbon.HIToolbox

/// A keyboard shortcut that works in every app. Carbon is old, but it is still Apple's
/// public way to do this without asking for Accessibility access.
final class HotKey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private(set) var isRegistered = false

    init(key: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, pointer in
            guard let pointer else { return noErr }
            MainActor.assumeIsolated {
                Unmanaged<HotKey>.fromOpaque(pointer).takeUnretainedValue().action()
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let id = EventHotKeyID(signature: 0x4E48_5542, id: 1)
        isRegistered = RegisterEventHotKey(UInt32(key), UInt32(modifiers), id,
                                           GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    func remove() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }
}
