import DDCKit
import Foundation

/// A failed write of one control within a preset.
public struct ControlFailure: Error {
    public let code: VCPCode
    public let underlying: Error

    public init(code: VCPCode, underlying: Error) {
        self.code = code
        self.underlying = underlying
    }
}

/// A one-line, user-facing description of any error from DDCKit or DDCKeysCore.
public func errorMessage(_ error: Error) -> String {
    switch error {
    case let error as DDCError:
        switch error {
        case .noReply:
            return "the display did not reply; check that DDC/CI is on in its menu"
        case .unsupported(let code):
            return "the display does not support \(code)"
        case .badReply:
            return "the display sent a malformed reply"
        case .transport(let status):
            return "the I2C transfer failed (IOReturn 0x\(String(UInt32(bitPattern: status), radix: 16)))"
        case .displayNotFound(let query):
            return "no display matches \"\(query)\""
        }
    case let error as ControlFailure:
        return "\(error.code): \(errorMessage(error.underlying))"
    case let error as ConfigError:
        return error.description
    case let error as HotkeyError:
        return error.description
    case let error as DisplayChoiceError:
        return error.description
    default:
        return error.localizedDescription
    }
}
