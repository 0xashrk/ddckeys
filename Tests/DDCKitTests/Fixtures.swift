@testable import DDCKit

/// Replays scripted read results and records every write.
final class FakeTransport: DDCTransport, @unchecked Sendable {
    var replies: [Result<[UInt8], DDCError>]
    var writes: [[UInt8]] = []
    var reads = 0

    init(_ replies: [Result<[UInt8], DDCError>]) { self.replies = replies }

    func write(_ bytes: [UInt8]) throws { writes.append(bytes) }

    func read(count: Int) throws -> [UInt8] {
        reads += 1
        guard !replies.isEmpty else { return [0x6E, 0x80, 0xBE] }
        return try replies.removeFirst().get()
    }
}

/// Frames a reply body the way a display does: source 0x6E, length, body, checksum over 0x50.
func reply(_ body: [UInt8]) -> [UInt8] {
    var bytes: [UInt8] = [0x6E, 0x80 | UInt8(body.count)] + body
    bytes.append(bytes.reduce(0x50, ^))
    return bytes
}

func vcpReply(_ code: UInt8, current: UInt16, maximum: UInt16, result: UInt8 = 0) -> [UInt8] {
    reply([0x02, result, code, 0x00, UInt8(maximum >> 8), UInt8(maximum & 0xFF), UInt8(current >> 8), UInt8(current & 0xFF)])
}

func capabilitiesFragment(offset: Int, _ data: some Collection<UInt8>) -> [UInt8] {
    reply([0xE3, UInt8(offset >> 8), UInt8(offset & 0xFF)] + data)
}

func testDisplay(_ transport: FakeTransport, retries: Int = 4) -> DDCDisplay {
    let display = DDCDisplay(transport: transport, readDelay: .zero, retries: retries)
    display.capabilitiesDelay = .zero
    return display
}

/// Read over DDC/CI from a Dell AW3423DWF (see docs/displays/AW3423DWF.md).
let aw3423dwfCapabilities = "(prot(monitor)type(LCD)model(AW3423DWF)cmds(01 02 03 07 0C E3 F3)vcp(02 04 05 08 10 12 14(01 05 08 0B 0C) 16 18 1A 52 60(0F 13 11 ) 62 AC AE B2 B6 C6 C8 C9 CA CC(02 0A 03 04 08 09 0D 06 ) D6(01 04 05) DC(00 05 ) DF E0 E1 E2(00 20 21 22 2F 04 1E 1F 0E 12 0B 1B 14 27 23 24 3A ) E3 E5 E8 E9(00 01 02 21 22 24 29 2A 2D 2E ) F0(0A 0D 0E 0F 10 11 13 31 32 34 36 ) EC(01 02 04 06) ED F1 F2 F4(10 11 12 13 14 15 16 17 30 31 32 33 40 41 42 43 45 44 46 ) FD)mswhql(1)asset_eep(40)mccs_ver(2.1))"
