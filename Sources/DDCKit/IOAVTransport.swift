import Foundation
import IOKit

// Private IOKit symbols used by DDC tools on Apple Silicon (m1ddc, MonitorControl).
@_silgen_name("IOAVServiceCreateWithService")
private func IOAVServiceCreateWithService(_ allocator: CFAllocator?, _ service: io_service_t) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOAVServiceReadI2C")
private func IOAVServiceReadI2C(_ service: CFTypeRef, _ chip: UInt32, _ offset: UInt32, _ buffer: UnsafeMutableRawPointer, _ length: UInt32) -> IOReturn
@_silgen_name("IOAVServiceWriteI2C")
private func IOAVServiceWriteI2C(_ service: CFTypeRef, _ chip: UInt32, _ offset: UInt32, _ buffer: UnsafeMutableRawPointer, _ length: UInt32) -> IOReturn

/// DDC/CI over an Apple Silicon `DCPAVServiceProxy`.
final class IOAVTransport: DDCTransport, @unchecked Sendable {
    /// 7-bit DDC/CI address of the display (0x6E/0x6F on the wire).
    private static let chipAddress: UInt32 = 0x37
    /// Host source address; IOAV sends it as the I2C "offset" byte.
    private static let hostAddress: UInt32 = 0x51

    private let service: CFTypeRef

    init?(service: io_service_t) {
        guard let av = IOAVServiceCreateWithService(kCFAllocatorDefault, service)?.takeRetainedValue() else { return nil }
        self.service = av
    }

    func write(_ bytes: [UInt8]) throws {
        var bytes = bytes
        let result = IOAVServiceWriteI2C(service, Self.chipAddress, Self.hostAddress, &bytes, UInt32(bytes.count))
        guard result == kIOReturnSuccess else { throw DDCError.transport(result) }
    }

    func read(count: Int) throws -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: count)
        let result = IOAVServiceReadI2C(service, Self.chipAddress, Self.hostAddress, &buffer, UInt32(count))
        guard result == kIOReturnSuccess else { throw DDCError.transport(result) }
        return buffer
    }
}
