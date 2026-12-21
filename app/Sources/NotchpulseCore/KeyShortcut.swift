/// A keyboard shortcut stored as a virtual key code plus modifiers.
/// Pure data so it can be tested; the app turns it into a Carbon hot key.
public struct KeyShortcut: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt16
    public var command: Bool
    public var option: Bool
    public var control: Bool
    public var shift: Bool

    public init(keyCode: UInt16, command: Bool = false, option: Bool = false, control: Bool = false, shift: Bool = false) {
        self.keyCode = keyCode
        self.command = command
        self.option = option
        self.control = control
        self.shift = shift
    }

    /// Control-Option-N: rarely used by other apps.
    public static let defaultOpen = KeyShortcut(keyCode: 45, option: true, control: true)

    /// A global shortcut needs Command, Option or Control so it can't swallow normal typing.
    public var isValid: Bool { (command || option || control) && Self.keyName(keyCode) != nil }

    /// Modifier symbols in Apple's order: ⌃ ⌥ ⇧ ⌘.
    public var modifierSymbols: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "")
    }

    public var displayString: String { modifierSymbols + (Self.keyName(keyCode) ?? "?") }

    /// Carbon modifier mask (cmdKey, shiftKey, optionKey, controlKey).
    public var carbonModifiers: UInt32 {
        (command ? 256 : 0) | (shift ? 512 : 0) | (option ? 2048 : 0) | (control ? 4096 : 0)
    }

    /// The same modifiers with another key.
    public func with(keyCode: UInt16) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, command: command, option: option, control: control, shift: shift)
    }

    /// Key codes for the number keys 1 to 9 on the main keyboard (ANSI layout).
    public static let digitKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    /// 1-based digit for a number key, or nil.
    public static func digit(forKeyCode code: UInt16) -> Int? {
        digitKeyCodes.firstIndex(of: code).map { $0 + 1 }
    }

    public static func keyName(_ code: UInt16) -> String? { names[code] }

    private static let names: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
        109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
}
