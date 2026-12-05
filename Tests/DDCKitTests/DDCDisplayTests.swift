import Testing
@testable import DDCKit

struct DDCDisplayTests {
    @Test func getSendsRequestAndParsesReply() throws {
        let transport = FakeTransport([.success(vcpReply(0x10, current: 40, maximum: 100))])
        #expect(try testDisplay(transport).get(.luminance) == VCPValue(current: 40, maximum: 100))
        #expect(transport.writes == [DDCPacket.getRequest(.luminance)])
    }

    @Test func getRetriesNoReplyAndBadReply() throws {
        var corrupt = vcpReply(0x10, current: 1, maximum: 100)
        corrupt[10] ^= 1
        let transport = FakeTransport([
            .success([0x6E, 0x80, 0xBE]),
            .success(corrupt),
            .failure(.transport(-536870212)),
            .success(vcpReply(0x10, current: 7, maximum: 100)),
        ])
        #expect(try testDisplay(transport).get(.luminance) == VCPValue(current: 7, maximum: 100))
        #expect(transport.writes.count == 4)
    }

    @Test func getGivesUpAfterRetries() {
        let transport = FakeTransport([])
        #expect(throws: DDCError.noReply) { try testDisplay(transport, retries: 2).get(.luminance) }
        #expect(transport.reads == 3)
    }

    @Test func unsupportedStopsRetrying() {
        let transport = FakeTransport([.success(vcpReply(0x62, current: 0, maximum: 0, result: 1))])
        #expect(throws: DDCError.unsupported(.volume)) { try testDisplay(transport).get(.volume) }
        #expect(transport.reads == 1)
    }

    @Test func setWritesOnceWithoutReading() throws {
        let transport = FakeTransport([])
        try testDisplay(transport).set(.contrast, 75)
        #expect(transport.writes == [DDCPacket.setRequest(.contrast, 75)])
        #expect(transport.reads == 0)
    }

    @Test func capabilitiesAssemblesFragments() throws {
        let data = Array(aw3423dwfCapabilities.utf8)
        var replies: [Result<[UInt8], DDCError>] = []
        var offset = 0
        while offset < data.count {
            let chunk = data[offset..<min(offset + 26, data.count)]
            if offset == 52 { replies.append(.success([0x6E, 0x80, 0xBE])) }  // busy once
            if offset == 78 { replies.append(.success(capabilitiesFragment(offset: 52, chunk))) }  // stale offset
            replies.append(.success(capabilitiesFragment(offset: offset, chunk)))
            offset += chunk.count
        }
        replies.append(.success(capabilitiesFragment(offset: offset, [])))
        let transport = FakeTransport(replies)

        let caps = try testDisplay(transport).capabilities()
        #expect(caps.raw == aw3423dwfCapabilities)
        #expect(caps.model == "AW3423DWF")
        #expect(transport.writes.last == DDCPacket.capabilitiesRequest(offset: data.count))
    }
}
