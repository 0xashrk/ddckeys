import Foundation
import Testing
@testable import DDCKit

/// Talks to a real Dell AW3423DWF. Run with `DDCKIT_HW=1 swift test --filter HardwareTests`.
/// Only reads, plus one write of luminance to the value it already has.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["DDCKIT_HW"] == "1"), .serialized)
struct HardwareTests {
    func aw3423dwf() throws -> DDCDisplay {
        let displays = DisplayLocator.externalDisplays()
        for display in displays {
            print("external:", display.displayID, display.name, display.uuid, display.serial ?? "-", display.ddc == nil ? "no DDC" : "DDC")
        }
        let display = try #require(displays.first { $0.name == "AW3423DWF" })
        return try #require(display.ddc)
    }

    func timed<T>(_ label: String, _ body: () throws -> T) rethrows -> T {
        let start = ContinuousClock.now
        let value = try body()
        print(label, value, "in", ContinuousClock.now - start)
        return value
    }

    @Test func readsControls() throws {
        let ddc = try aw3423dwf()
        _ = try timed("luminance", { try ddc.get(.luminance) })
        let contrast = try timed("contrast", { try ddc.get(.contrast) })
        _ = try timed("colorPreset", { try ddc.get(.colorPreset) })
        #expect(contrast.maximum == 100)
    }

    @Test func capabilitiesMatchDoc() throws {
        let ddc = try aw3423dwf()
        let caps = try timed("capabilities", { try ddc.capabilities() })
        #expect(caps.raw == aw3423dwfCapabilities)
        #expect(caps.model == "AW3423DWF")
    }

    @Test func noOpLuminanceWrite() throws {
        let ddc = try aw3423dwf()
        let before = try ddc.get(.luminance)
        try timed("set luminance \(before.current)", { try ddc.set(.luminance, before.current) })
        let after = try timed("luminance after set", { try ddc.get(.luminance) })
        #expect(after.current == before.current)
    }
}
