import CoreGraphics
import DDCKit
import Testing
@testable import DDCKeysCore

struct DisplaysTests {
    let builtin = ScreenInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), isBuiltin: true)
    let right = ScreenInfo(id: 2, frame: CGRect(x: 1512, y: -400, width: 3440, height: 1440), isBuiltin: false)
    let left = ScreenInfo(id: 3, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), isBuiltin: false)

    @Test func pointerOnBuiltinPassesThrough() {
        #expect(PointerTarget(pointer: CGPoint(x: 700, y: 500), screens: [builtin, right]) == .builtin)
    }

    @Test func pointerOnExternalTargetsIt() {
        #expect(PointerTarget(pointer: CGPoint(x: 2000, y: -100), screens: [builtin, right, left]) == .external(2))
        #expect(PointerTarget(pointer: CGPoint(x: -5, y: 10), screens: [builtin, right, left]) == .external(3))
        #expect(PointerTarget(pointer: CGPoint(x: 1512, y: 0), screens: [builtin, right]) == .external(2))
    }

    @Test func mirroredBuiltinWins() {
        let mirror = ScreenInfo(id: 4, frame: builtin.frame, isBuiltin: false)
        #expect(PointerTarget(pointer: CGPoint(x: 10, y: 10), screens: [mirror, builtin]) == .builtin)
    }

    @Test func pointerOffEveryScreenPassesThrough() {
        #expect(PointerTarget(pointer: CGPoint(x: 99999, y: 0), screens: [builtin, right]) == .builtin)
        #expect(PointerTarget(pointer: .zero, screens: []) == .builtin)
    }

    let dell = ExternalDisplay(displayID: 2, name: "AW3423DWF", uuid: "5FF06E04-8977-4498-9427-D68D62184664", serial: "ABC", ddc: ddcDisplay())
    let lg = ExternalDisplay(displayID: 3, name: "LG HDR 4K", uuid: "37D8832A-2D66-02CA-B9F7-8F30A301B230", serial: nil, ddc: ddcDisplay())
    let sidecar = ExternalDisplay(displayID: 5, name: "Sidecar Display", uuid: "11111111-2222-3333-4444-555555555555", serial: nil, ddc: nil)

    func choose(_ query: String?, _ displays: [ExternalDisplay], pointer: PointerTarget = .builtin) throws -> CGDirectDisplayID {
        try DisplayChoice.choose(query, from: displays, pointer: pointer).displayID
    }

    @Test func choosesByIndexNameOrUUID() throws {
        #expect(try choose("2", [dell, lg]) == 3)
        #expect(try choose("aw34", [dell, lg]) == 2)
        #expect(try choose("37d8832a", [dell, lg]) == 3)
        #expect(try choose("lg hdr 4k", [dell, lg]) == 3)
    }

    @Test func exactNameBeatsSubstring() throws {
        let dell2 = ExternalDisplay(displayID: 6, name: "AW3423DWF 2", uuid: "6", serial: nil, ddc: nil)
        #expect(try choose("aw3423dwf", [dell, dell2]) == 2)
    }

    @Test func reportsMissingAndAmbiguousMatches() {
        #expect(throws: DisplayChoiceError.notFound("3")) { try choose("3", [dell, lg]) }
        #expect(throws: DisplayChoiceError.notFound("0")) { try choose("0", [dell, lg]) }
        #expect(throws: DisplayChoiceError.notFound("benq")) { try choose("benq", [dell, lg]) }
        #expect(throws: DisplayChoiceError.ambiguous("d", ["AW3423DWF", "LG HDR 4K"])) { try choose("d", [dell, lg]) }
        #expect(throws: DisplayChoiceError.noExternalDisplay) { try choose(nil, []) }
    }

    @Test func defaultsToPointerThenTheOnlyDDCDisplay() throws {
        #expect(try choose(nil, [dell, lg], pointer: .external(3)) == 3)
        #expect(try choose(nil, [dell, sidecar]) == 2)
        #expect(try choose(nil, [sidecar], pointer: .external(5)) == 5)
        #expect(throws: DisplayChoiceError.severalDisplays(["AW3423DWF", "LG HDR 4K"])) { try choose(nil, [dell, lg]) }
    }

    @Test func requiresDDC() {
        #expect(throws: DisplayChoiceError.noDDC("Sidecar Display")) { try DisplayChoice.ddc(of: sidecar) }
    }
}

private func ddcDisplay() -> DDCDisplay {
    DDCDisplay(transport: RecordingTransport(), readDelay: .zero, retries: 0)
}
