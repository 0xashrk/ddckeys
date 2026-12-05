/// DDC/CI framing (VESA DDC/CI 1.1). Pure functions, no I/O.
enum DDCPacket {
    /// Host address byte 0x51 and display write address 0x6E are part of the request checksum.
    static let requestChecksumSeed: UInt8 = 0x6E ^ 0x51
    /// Replies are checksummed against the virtual host read address 0x50.
    static let replyChecksumSeed: UInt8 = 0x50
    /// Header (0x6E, length, 0xE3, offset hi, offset lo) + 32 data bytes + checksum.
    static let capabilitiesReplySize = 38
    static let vcpReplySize = 11

    static func frame(_ payload: [UInt8]) -> [UInt8] {
        var bytes = [0x80 | UInt8(payload.count)] + payload
        bytes.append(bytes.reduce(requestChecksumSeed, ^))
        return bytes
    }

    static func getRequest(_ code: VCPCode) -> [UInt8] {
        frame([0x01, code.rawValue])
    }

    static func setRequest(_ code: VCPCode, _ value: UInt16) -> [UInt8] {
        frame([0x03, code.rawValue, UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    static func capabilitiesRequest(offset: Int) -> [UInt8] {
        frame([0xF3, UInt8((offset >> 8) & 0xFF), UInt8(offset & 0xFF)])
    }

    /// Checks source address, length and checksum; returns the message body
    /// (the `length` bytes after the length byte).
    static func body(of reply: [UInt8]) throws -> ArraySlice<UInt8> {
        guard reply.count >= 2, reply[0] == 0x6E, reply[1] & 0x80 != 0 else { throw DDCError.badReply }
        let length = Int(reply[1] & 0x7F)
        guard length > 0 else { throw DDCError.noReply }
        guard reply.count > 2 + length else { throw DDCError.badReply }
        let checksum = reply[0..<(2 + length)].reduce(replyChecksumSeed, ^)
        guard checksum == reply[2 + length] else { throw DDCError.badReply }
        return reply[2..<(2 + length)]
    }

    static func parseVCPReply(_ reply: [UInt8], code: VCPCode) throws -> VCPValue {
        let body = Array(try body(of: reply))
        // 02 result code type max-hi max-lo cur-hi cur-lo
        guard body.count == 8, body[0] == 0x02 else { throw DDCError.badReply }
        if body[1] == 0x01 { throw DDCError.unsupported(code) }
        guard body[1] == 0x00, body[2] == code.rawValue else { throw DDCError.badReply }
        return VCPValue(
            current: UInt16(body[6]) << 8 | UInt16(body[7]),
            maximum: UInt16(body[4]) << 8 | UInt16(body[5])
        )
    }

    /// Returns the fragment's data bytes; empty means the string has ended.
    static func parseCapabilitiesFragment(_ reply: [UInt8], offset: Int) throws -> ArraySlice<UInt8> {
        let body = try body(of: reply)
        let start = body.startIndex
        guard body.count >= 3, body[start] == 0xE3,
              Int(body[start + 1]) << 8 | Int(body[start + 2]) == offset
        else { throw DDCError.badReply }
        return body[(start + 3)...]
    }
}
