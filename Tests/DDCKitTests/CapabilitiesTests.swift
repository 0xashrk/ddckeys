import Testing
@testable import DDCKit

struct CapabilitiesTests {
    @Test func parsesAW3423DWF() {
        let caps = Capabilities.parse(aw3423dwfCapabilities)
        #expect(caps.model == "AW3423DWF")
        #expect(caps.mccsVersion == "2.1")
        #expect(caps.codes[0x10] == [])
        #expect(caps.codes[0x14] == [0x01, 0x05, 0x08, 0x0B, 0x0C])
        #expect(caps.codes[0x60] == [0x0F, 0x13, 0x11])
        #expect(caps.codes[0xDC] == [0x00, 0x05])
        #expect(caps.codes[0xFD] == [])
        #expect(caps.codes[0xF3] == nil)  // in cmds(), not vcp()
        #expect(caps.codes.count == 39)
    }

    @Test func toleratesMissingOuterParensAndSpacing() {
        let caps = Capabilities.parse("  model( X1 ) vcp( 10 12(1 2(3) 4 ) 14 ) mccs_ver(2.2)  ")
        #expect(caps.model == "X1")
        #expect(caps.mccsVersion == "2.2")
        #expect(caps.codes == [0x10: [], 0x12: [1, 2, 3, 4], 0x14: []])
    }

    @Test func emptyStringHasNoFields() {
        let caps = Capabilities.parse("")
        #expect(caps.model == nil && caps.mccsVersion == nil && caps.codes.isEmpty)
    }
}
