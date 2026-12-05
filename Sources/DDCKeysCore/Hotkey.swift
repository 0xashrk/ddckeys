import Carbon.HIToolbox

/// A global hotkey in Carbon terms, for RegisterEventHotKey.
public struct Hotkey: Hashable, Sendable, CustomStringConvertible {
    /// Virtual key code, such as kVK_ANSI_1.
    public let keyCode: UInt32
    /// Carbon modifier mask of controlKey, optionKey, shiftKey and cmdKey.
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Parses modifiers and one key joined by "+", in any case, such as "ctrl+opt+cmd+1".
    /// A hotkey needs ctrl, opt or cmd unless its key is F1–F20, so it cannot swallow typing.
    public init(parsing text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { throw HotkeyError.empty }
        var modifiers: UInt32 = 0
        var keyCode: UInt32?
        for part in trimmed.lowercased().split(separator: "+", omittingEmptySubsequences: false) {
            let name = part.trimmingCharacters(in: .whitespaces)
            if let modifier = Self.modifierNames.first(where: { $0.names.contains(name) }) {
                modifiers |= modifier.mask
            } else if let key = Self.keyNames.first(where: { $0.names.contains(name) }) {
                guard keyCode == nil else { throw HotkeyError.twoKeys(text) }
                keyCode = key.code
            } else {
                throw HotkeyError.unknownPart(name.isEmpty ? "+" : name, in: text)
            }
        }
        guard let keyCode else { throw HotkeyError.noKey(text) }
        let commandLike = UInt32(controlKey | optionKey | cmdKey)
        guard modifiers & commandLike != 0 || Self.functionKeyCodes.contains(Int(keyCode)) else {
            throw HotkeyError.noModifier(text)
        }
        self.init(keyCode: keyCode, modifiers: modifiers)
    }

    /// Canonical form, modifiers in macOS menu order: "ctrl+opt+shift+cmd+1".
    public var description: String {
        let names = Self.modifierNames.filter { modifiers & $0.mask != 0 }.map { $0.names[0] }
        let key = Self.keyNames.first { $0.code == keyCode }?.names[0] ?? "key\(keyCode)"
        return (names + [key]).joined(separator: "+")
    }

    private static let modifierNames: [(names: [String], mask: UInt32)] = [
        (["ctrl", "control", "⌃"], UInt32(controlKey)),
        (["opt", "option", "alt", "⌥"], UInt32(optionKey)),
        (["shift", "⇧"], UInt32(shiftKey)),
        (["cmd", "command", "⌘"], UInt32(cmdKey)),
    ]

    private static let functionKeyCodes: [Int] = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    /// Names for each key on an ANSI layout; the first name is canonical.
    private static let keyNames: [(names: [String], code: UInt32)] = {
        let letters: [(String, Int)] = [
            ("a", kVK_ANSI_A), ("b", kVK_ANSI_B), ("c", kVK_ANSI_C), ("d", kVK_ANSI_D), ("e", kVK_ANSI_E),
            ("f", kVK_ANSI_F), ("g", kVK_ANSI_G), ("h", kVK_ANSI_H), ("i", kVK_ANSI_I), ("j", kVK_ANSI_J),
            ("k", kVK_ANSI_K), ("l", kVK_ANSI_L), ("m", kVK_ANSI_M), ("n", kVK_ANSI_N), ("o", kVK_ANSI_O),
            ("p", kVK_ANSI_P), ("q", kVK_ANSI_Q), ("r", kVK_ANSI_R), ("s", kVK_ANSI_S), ("t", kVK_ANSI_T),
            ("u", kVK_ANSI_U), ("v", kVK_ANSI_V), ("w", kVK_ANSI_W), ("x", kVK_ANSI_X), ("y", kVK_ANSI_Y),
            ("z", kVK_ANSI_Z),
            ("0", kVK_ANSI_0), ("1", kVK_ANSI_1), ("2", kVK_ANSI_2), ("3", kVK_ANSI_3), ("4", kVK_ANSI_4),
            ("5", kVK_ANSI_5), ("6", kVK_ANSI_6), ("7", kVK_ANSI_7), ("8", kVK_ANSI_8), ("9", kVK_ANSI_9),
        ]
        let named: [([String], Int)] = [
            (["minus", "-"], kVK_ANSI_Minus), (["equal", "="], kVK_ANSI_Equal),
            (["leftbracket", "["], kVK_ANSI_LeftBracket), (["rightbracket", "]"], kVK_ANSI_RightBracket),
            (["semicolon", ";"], kVK_ANSI_Semicolon), (["quote", "'"], kVK_ANSI_Quote),
            (["comma", ","], kVK_ANSI_Comma), (["period", "."], kVK_ANSI_Period),
            (["slash", "/"], kVK_ANSI_Slash), (["backslash", "\\"], kVK_ANSI_Backslash),
            (["grave", "`"], kVK_ANSI_Grave),
            (["space"], kVK_Space), (["return", "enter"], kVK_Return), (["tab"], kVK_Tab),
            (["escape", "esc"], kVK_Escape), (["delete", "backspace"], kVK_Delete),
            (["forwarddelete"], kVK_ForwardDelete), (["home"], kVK_Home), (["end"], kVK_End),
            (["pageup"], kVK_PageUp), (["pagedown"], kVK_PageDown),
            (["left"], kVK_LeftArrow), (["right"], kVK_RightArrow), (["up"], kVK_UpArrow), (["down"], kVK_DownArrow),
        ]
        return letters.map { ([$0.0], UInt32($0.1)) }
            + functionKeyCodes.enumerated().map { (["f\($0.offset + 1)"], UInt32($0.element)) }
            + named.map { ($0.0, UInt32($0.1)) }
    }()
}

public enum HotkeyError: Error, Equatable, CustomStringConvertible {
    case empty
    case unknownPart(String, in: String)
    case noKey(String)
    case twoKeys(String)
    case noModifier(String)

    public var description: String {
        switch self {
        case .empty:
            return "the hotkey is empty"
        case .unknownPart(let part, let text):
            return "hotkey \"\(text)\": \"\(part)\" is not a modifier (ctrl, opt, shift, cmd) or a key"
        case .noKey(let text):
            return "hotkey \"\(text)\" has no key"
        case .twoKeys(let text):
            return "hotkey \"\(text)\" has more than one key"
        case .noModifier(let text):
            return "hotkey \"\(text)\" needs ctrl, opt or cmd, or an F key"
        }
    }
}
