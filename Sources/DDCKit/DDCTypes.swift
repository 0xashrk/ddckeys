/// A VCP feature value as reported by the display.
public struct VCPValue: Sendable, Equatable {
    public let current: UInt16
    public let maximum: UInt16

    public init(current: UInt16, maximum: UInt16) {
        self.current = current
        self.maximum = maximum
    }
}

public enum DDCError: Error, Equatable {
    /// The display sent nothing, or a null message (it was busy).
    case noReply
    /// The display reported that it does not support this code.
    case unsupported(VCPCode)
    /// The reply had a wrong header, length, checksum, opcode or code.
    case badReply
    /// An I2C call failed with this IOReturn.
    case transport(Int32)
    case displayNotFound(String)
}

/// Raw I2C access to a display's DDC/CI endpoint. `write` takes a framed
/// request (length byte, payload, checksum); `read` returns the raw reply,
/// starting with the display's source address 0x6E.
public protocol DDCTransport: Sendable {
    func write(_ bytes: [UInt8]) throws
    func read(count: Int) throws -> [UInt8]
}
