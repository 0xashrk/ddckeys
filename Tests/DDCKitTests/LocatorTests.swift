import Testing
@testable import DDCKit

struct LocatorTests {
    typealias Attributes = DisplayLocator.ProductAttributes

    @Test func prefersSerialMatchThenVendorModel() {
        let a = Attributes(vendor: 0x10AC, model: 0xA215, serial: 1, name: "A")
        let b = Attributes(vendor: 0x10AC, model: 0xA215, serial: 2, name: "B")
        var candidates = [DisplayLocator.Candidate(attributes: a), DisplayLocator.Candidate(attributes: b)]

        #expect(DisplayLocator.takeMatch(vendor: 0x10AC, model: 0xA215, serial: 2, from: &candidates)?.attributes == b)
        #expect(DisplayLocator.takeMatch(vendor: 0x10AC, model: 0xA215, serial: 0, from: &candidates)?.attributes == a)
        #expect(DisplayLocator.takeMatch(vendor: 0x10AC, model: 0xA215, serial: 1, from: &candidates) == nil)
    }
}
