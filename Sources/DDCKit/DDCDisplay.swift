import Foundation

/// One display's DDC/CI channel. All I/O on an instance is serialised.
public final class DDCDisplay: @unchecked Sendable {
    let transport: DDCTransport
    let readDelay: Duration
    let retries: Int
    /// Displays need longer to assemble capabilities fragments.
    var capabilitiesDelay: Duration = .milliseconds(150)
    /// MCCS asks hosts to leave time after a write before the next command.
    var minimumGap: Duration
    /// Caps the capabilities string at 64 fragments to stop a looping display.
    var maxCapabilitiesFragments = 64

    private let lock = NSLock()
    private var lastWrite: ContinuousClock.Instant?

    public init(transport: DDCTransport, readDelay: Duration = .milliseconds(50), retries: Int = 4) {
        self.transport = transport
        self.readDelay = readDelay
        self.retries = retries
        self.minimumGap = readDelay
    }

    public func get(_ code: VCPCode) throws -> VCPValue {
        try locked {
            try withRetries {
                try send(DDCPacket.getRequest(code))
                sleep(readDelay)
                return try DDCPacket.parseVCPReply(transport.read(count: DDCPacket.vcpReplySize), code: code)
            }
        }
    }

    public func set(_ code: VCPCode, _ value: UInt16) throws {
        try locked {
            try withRetries { try send(DDCPacket.setRequest(code, value)) }
        }
    }

    public func capabilities() throws -> Capabilities {
        try locked {
            var data: [UInt8] = []
            for _ in 0..<maxCapabilitiesFragments {
                let offset = data.count
                let fragment = try withRetries {
                    try send(DDCPacket.capabilitiesRequest(offset: offset))
                    sleep(capabilitiesDelay)
                    return try DDCPacket.parseCapabilitiesFragment(
                        transport.read(count: DDCPacket.capabilitiesReplySize), offset: offset)
                }
                if fragment.isEmpty { break }
                data += fragment
            }
            // Some displays end the string with a NUL.
            while data.last == 0 { data.removeLast() }
            return Capabilities.parse(String(decoding: data, as: UTF8.self))
        }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    private func send(_ bytes: [UInt8]) throws {
        if let lastWrite {
            let elapsed = ContinuousClock.now - lastWrite
            if elapsed < minimumGap { sleep(minimumGap - elapsed) }
        }
        lastWrite = .now
        try transport.write(bytes)
    }

    /// Retries on noReply, badReply and transport errors; `unsupported` is final.
    private func withRetries<T>(_ body: () throws -> T) throws -> T {
        var attempt = 0
        while true {
            do {
                return try body()
            } catch let error as DDCError {
                if case .unsupported = error { throw error }
                if attempt >= retries { throw error }
                attempt += 1
            }
        }
    }

    private func sleep(_ duration: Duration) {
        guard duration > .zero else { return }
        let (seconds, attoseconds) = duration.components
        Thread.sleep(forTimeInterval: Double(seconds) + Double(attoseconds) / 1e18)
    }
}
