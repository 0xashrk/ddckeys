import ColorSync
import CoreGraphics
import Foundation
import IOKit

public struct ExternalDisplay: Sendable {
    public let displayID: CGDirectDisplayID
    public let name: String
    public let uuid: String
    public let serial: String?
    /// nil when no DDC-capable AV service matched this display.
    public let ddc: DDCDisplay?

    public init(displayID: CGDirectDisplayID, name: String, uuid: String, serial: String?, ddc: DDCDisplay?) {
        self.displayID = displayID
        self.name = name
        self.uuid = uuid
        self.serial = serial
        self.ddc = ddc
    }
}

public enum DisplayLocator {
    /// Online, non-built-in displays, each paired with its DDC channel when one is found.
    public static func externalDisplays() -> [ExternalDisplay] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }

        var candidates = framebuffers()
        return ids.prefix(Int(count)).filter { CGDisplayIsBuiltin($0) == 0 }.map { id in
            let match = takeMatch(
                vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                serial: CGDisplaySerialNumber(id), from: &candidates)
            let uuid = CGDisplayCreateUUIDFromDisplayID(id)
                .flatMap { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String? } ?? ""
            return ExternalDisplay(
                displayID: id,
                name: match?.attributes.name ?? "Display \(id)",
                uuid: uuid,
                serial: match?.attributes.serialText,
                ddc: match?.service.flatMap(IOAVTransport.init(service:)).map { DDCDisplay(transport: $0) }
            )
        }
    }

    struct ProductAttributes: Equatable {
        var vendor: UInt32
        var model: UInt32
        var serial: UInt32
        var name: String?
        var alphanumericSerial: String?

        var serialText: String? {
            alphanumericSerial ?? (serial != 0 ? String(serial) : nil)
        }
    }

    struct Candidate {
        var attributes: ProductAttributes
        var service: io_service_t?
    }

    /// Picks the framebuffer for a CG display: exact vendor/model/serial first,
    /// then vendor/model (some displays report a different or zero serial to CG).
    static func takeMatch(vendor: UInt32, model: UInt32, serial: UInt32, from candidates: inout [Candidate]) -> Candidate? {
        let index = candidates.firstIndex {
            $0.attributes.vendor == vendor && $0.attributes.model == model && $0.attributes.serial == serial
        } ?? candidates.firstIndex { $0.attributes.vendor == vendor && $0.attributes.model == model }
        return index.map { candidates.remove(at: $0) }
    }

    /// Walks the IOService plane in order. Each external framebuffer
    /// (IOMobileFramebufferShim / AppleCLCD2 with DisplayAttributes) is followed in
    /// the tree by its own DCPAVServiceProxy with Location "External" (as m1ddc relies on).
    static func framebuffers() -> [Candidate] {
        var iterator = io_iterator_t()
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        guard root != 0 else { return [] }
        defer { IOObjectRelease(root) }
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }

        // The registry can change during the walk, for example while an app starts up or a
        // display wakes. IOKit then invalidates the iterator and the walk ends early, so walk again.
        var attempt = 1
        while true {
            let result = scan(iterator)
            if IOIteratorIsValid(iterator) != 0 || attempt == maxScanAttempts { return result }
            for candidate in result {
                if let service = candidate.service { IOObjectRelease(service) }
            }
            IOIteratorReset(iterator)
            attempt += 1
        }
    }

    private static let maxScanAttempts = 5

    private static func scan(_ iterator: io_iterator_t) -> [Candidate] {
        var result: [Candidate] = []
        var pending: ProductAttributes?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            var keep = false
            switch className(entry) {
            case "IOMobileFramebufferShim", "AppleCLCD2":
                pending = productAttributes(entry)
            case "DCPAVServiceProxy":
                if let attributes = pending, property(entry, "Location") as? String == "External" {
                    result.append(Candidate(attributes: attributes, service: entry))
                    keep = true
                    pending = nil
                }
            default:
                break
            }
            if !keep { IOObjectRelease(entry) }
        }
        return result
    }

    private static func className(_ entry: io_registry_entry_t) -> String {
        var name = [CChar](repeating: 0, count: 128)
        IOObjectGetClass(entry, &name)
        return String(cString: name)
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func productAttributes(_ entry: io_registry_entry_t) -> ProductAttributes? {
        guard let display = property(entry, "DisplayAttributes") as? [String: Any],
              let product = display["ProductAttributes"] as? [String: Any],
              let vendor = (product["LegacyManufacturerID"] as? NSNumber)?.uint32Value,
              let model = (product["ProductID"] as? NSNumber)?.uint32Value
        else { return nil }
        return ProductAttributes(
            vendor: vendor,
            model: model,
            serial: (product["SerialNumber"] as? NSNumber)?.uint32Value ?? 0,
            name: product["ProductName"] as? String,
            alphanumericSerial: product["AlphanumericSerialNumber"] as? String
        )
    }
}
