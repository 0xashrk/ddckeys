import Carbon.HIToolbox
import Testing
@testable import DDCKeysCore

struct HotkeyTests {
    @Test func parsesModifiersAndKey() throws {
        let hotkey = try Hotkey(parsing: "ctrl+opt+cmd+1")
        #expect(hotkey.keyCode == UInt32(kVK_ANSI_1))
        #expect(hotkey.modifiers == UInt32(controlKey | optionKey | cmdKey))
    }

    @Test func acceptsAliasesCaseAndSpaces() throws {
        let hotkey = try Hotkey(parsing: " Command + Shift + Option + F5 ")
        #expect(hotkey == Hotkey(keyCode: UInt32(kVK_F5), modifiers: UInt32(cmdKey | shiftKey | optionKey)))
        #expect(try Hotkey(parsing: "control+alt+/").keyCode == UInt32(kVK_ANSI_Slash))
        #expect(try Hotkey(parsing: "cmd+opt+left").keyCode == UInt32(kVK_LeftArrow))
    }

    @Test func describesCanonically() throws {
        #expect(try Hotkey(parsing: "cmd+shift+ctrl+opt+Equal").description == "ctrl+opt+shift+cmd+equal")
        #expect(try Hotkey(parsing: "F13").description == "f13")
    }

    @Test func functionKeysNeedNoModifier() throws {
        #expect(try Hotkey(parsing: "f19") == Hotkey(keyCode: UInt32(kVK_F19), modifiers: 0))
    }

    @Test func rejectsBadHotkeys() {
        #expect(throws: HotkeyError.empty) { try Hotkey(parsing: "  ") }
        #expect(throws: HotkeyError.noKey("ctrl+opt")) { try Hotkey(parsing: "ctrl+opt") }
        #expect(throws: HotkeyError.twoKeys("ctrl+1+2")) { try Hotkey(parsing: "ctrl+1+2") }
        #expect(throws: HotkeyError.unknownPart("hyper", in: "hyper+1")) { try Hotkey(parsing: "hyper+1") }
        #expect(throws: HotkeyError.unknownPart("+", in: "ctrl++1")) { try Hotkey(parsing: "ctrl++1") }
        #expect(throws: HotkeyError.noModifier("1")) { try Hotkey(parsing: "1") }
        #expect(throws: HotkeyError.noModifier("shift+a")) { try Hotkey(parsing: "shift+a") }
    }
}
