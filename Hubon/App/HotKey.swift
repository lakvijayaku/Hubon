import AppKit
import Carbon.HIToolbox

/// The keys that open the command bar from any app.
struct Shortcut: Equatable {
    var key: Int                            // which key on the keyboard, whatever is printed on it
    var modifiers: NSEvent.ModifierFlags

    static let standard = Shortcut(key: kVK_ANSI_N, modifiers: .option)
    static let allowed: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    init(key: Int, modifiers: NSEvent.ModifierFlags) {
        self.key = key
        self.modifiers = modifiers.intersection(Self.allowed)
    }

    var stored: [Int] { [key, Int(modifiers.rawValue)] }
    init?(stored: [Int]) {
        guard stored.count == 2, (0...127).contains(stored[0]), stored[1] >= 0 else { return nil }
        self.init(key: stored[0], modifiers: NSEvent.ModifierFlags(rawValue: UInt(stored[1])))
        guard isUsable else { return nil }
    }

    private static let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
                                       kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]

    /// A plain letter would stop you from typing it anywhere, so letters need a second key.
    var isUsable: Bool {
        !modifiers.isDisjoint(with: [.command, .option, .control]) || Self.functionKeys.contains(key)
    }

    var carbonModifiers: Int {
        (modifiers.contains(.command) ? cmdKey : 0) | (modifiers.contains(.option) ? optionKey : 0)
            | (modifiers.contains(.control) ? controlKey : 0) | (modifiers.contains(.shift) ? shiftKey : 0)
    }

    /// For example ["⌥ option", "N"], one for each key on the keyboard.
    var keys: [String] {
        let names: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃ control"), (.option, "⌥ option"), (.shift, "⇧ shift"), (.command, "⌘ command")]
        return names.filter { modifiers.contains($0.0) }.map(\.1) + [keyName]
    }

    /// For example ⌥N.
    var label: String { keys.dropLast().compactMap(\.first).map(String.init).joined() + keyName }

    private var keyName: String {
        if let index = Self.functionKeys.firstIndex(of: key) { return "F\(index + 1)" }
        let special = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "esc",
                       kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                       kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤"]
        return special[key] ?? Self.letter(key) ?? "Key \(key)"
    }

    /// What this key types on the keyboard you use, so a French keyboard shows its own letters.
    private static func letter(_ key: Int) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &characters)
        }
        let text = String(utf16CodeUnits: characters, count: length).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return status == noErr && !text.isEmpty ? text.uppercased() : nil
    }
}

/// A keyboard shortcut that works in every app. Carbon is old, but it is still Apple's
/// public way to do this without asking for Accessibility access.
final class HotKey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private(set) var isRegistered = false

    init(_ shortcut: Shortcut, action: @escaping () -> Void) {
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
        isRegistered = RegisterEventHotKey(UInt32(shortcut.key), UInt32(shortcut.carbonModifiers), id,
                                           GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    func remove() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }
}
