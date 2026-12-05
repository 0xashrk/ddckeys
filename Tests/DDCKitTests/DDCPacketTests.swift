import Testing
@testable import DDCKit

struct DDCPacketTests {
    @Test func getRequestMatchesWire() {
        // Bytes verified against an AW3423DWF.
        #expect(DDCPacket.getRequest(.luminance) == [0x82, 0x01, 0x10, 0xAC])
        #expect(DDCPacket.getRequest(.contrast) == [0x82, 0x01, 0x12, 0xAE])
    }

    @Test func setRequestEncodesBigEndianValue() {
        let bytes = DDCPacket.setRequest(.luminance, 0x0132)
        #expect(Array(bytes.prefix(5)) == [0x84, 0x03, 0x10, 0x01, 0x32])
        #expect(bytes[5] == ([0x6E, 0x51] + bytes.prefix(5)).reduce(0, ^))
    }

    @Test func capabilitiesRequestEncodesOffset() {
        #expect(DDCPacket.capabilitiesRequest(offset: 0) == [0x83, 0xF3, 0x00, 0x00, 0x4F])
        #expect(Array(DDCPacket.capabilitiesRequest(offset: 0x0120).prefix(4)) == [0x83, 0xF3, 0x01, 0x20])
    }

    @Test func parsesRealVCPReply() throws {
        // Luminance reply captured from an AW3423DWF: current 0, max 100.
        let wire: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x00, 0xC0, 0x6E]
        #expect(try DDCPacket.parseVCPReply(wire, code: .luminance) == VCPValue(current: 0, maximum: 100))
        let contrast: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x12, 0x00, 0x00, 0x64, 0x00, 0x4B, 0x89]
        #expect(try DDCPacket.parseVCPReply(contrast, code: .contrast) == VCPValue(current: 75, maximum: 100))
    }

    @Test func rejectsBadChecksum() {
        var wire = vcpReply(0x10, current: 5, maximum: 100)
        wire[10] ^= 0xFF
        #expect(throws: DDCError.badReply) { try DDCPacket.parseVCPReply(wire, code: .luminance) }
    }

    @Test func rejectsReplyForAnotherCode() {
        #expect(throws: DDCError.badReply) {
            try DDCPacket.parseVCPReply(vcpReply(0x12, current: 5, maximum: 100), code: .luminance)
        }
    }

    @Test func reportsUnsupported() {
        #expect(throws: DDCError.unsupported(.volume)) {
            try DDCPacket.parseVCPReply(vcpReply(0x62, current: 0, maximum: 0, result: 1), code: .volume)
        }
    }

    @Test func nullMessageIsNoReply() {
        #expect(throws: DDCError.noReply) { try DDCPacket.parseVCPReply([0x6E, 0x80, 0xBE], code: .luminance) }
    }

    @Test func zeroedBufferIsBadReply() {
        #expect(throws: DDCError.badReply) {
            try DDCPacket.parseVCPReply([UInt8](repeating: 0, count: 11), code: .luminance)
        }
    }

    @Test func capabilitiesFragmentChecksOffset() throws {
        let wire = capabilitiesFragment(offset: 26, Array("abc".utf8))
        #expect(Array(try DDCPacket.parseCapabilitiesFragment(wire, offset: 26)) == Array("abc".utf8))
        #expect(throws: DDCError.badReply) { try DDCPacket.parseCapabilitiesFragment(wire, offset: 0) }
    }
}
