import CoreGraphics
import DDCKit

/// An active display and where it sits on the desktop.
public struct ScreenInfo: Equatable, Sendable {
    public let id: CGDirectDisplayID
    /// Global display coordinates with the origin at the main display's top left, as in
    /// CGDisplayBounds and CGEvent locations.
    public let frame: CGRect
    public let isBuiltin: Bool

    public init(id: CGDirectDisplayID, frame: CGRect, isBuiltin: Bool) {
        self.id = id
        self.frame = frame
        self.isBuiltin = isBuiltin
    }

    public static func active() -> [ScreenInfo] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map {
            ScreenInfo(id: $0, frame: CGDisplayBounds($0), isBuiltin: CGDisplayIsBuiltin($0) != 0)
        }
    }
}

/// The display a brightness key should act on.
public enum PointerTarget: Equatable, Sendable {
    /// The built-in display, or no display at all: macOS handles the key.
    case builtin
    case external(CGDirectDisplayID)

    /// Mirrored displays share a frame; then the built-in one wins, keeping Apple's behaviour.
    public init(pointer: CGPoint, screens: [ScreenInfo]) {
        let hits = screens.filter { $0.frame.contains(pointer) }
        if !hits.contains(where: \.isBuiltin), let external = hits.first {
            self = .external(external.id)
        } else {
            self = .builtin
        }
    }

    /// The target for the pointer's current location.
    public static func current() -> PointerTarget {
        PointerTarget(pointer: CGEvent(source: nil)?.location ?? .zero, screens: ScreenInfo.active())
    }
}

public enum DisplayChoice {
    /// Picks an external display. `query` is a 1-based index from `ddckeys list`, or a name or
    /// UUID substring in any case, where an exact name or UUID beats substrings. Without a
    /// query: the external display under the pointer, else the only external display with DDC.
    public static func choose(
        _ query: String?, from displays: [ExternalDisplay], pointer: PointerTarget
    ) throws -> ExternalDisplay {
        guard !displays.isEmpty else { throw DisplayChoiceError.noExternalDisplay }
        guard let query else {
            if case .external(let id) = pointer, let display = displays.first(where: { $0.displayID == id }) {
                return display
            }
            let withDDC = displays.filter { $0.ddc != nil }
            if withDDC.count == 1 { return withDDC[0] }
            throw DisplayChoiceError.severalDisplays(displays.map(\.name))
        }
        if query.allSatisfy(\.isNumber) {
            guard let index = Int(query), displays.indices.contains(index - 1) else {
                throw DisplayChoiceError.notFound(query)
            }
            return displays[index - 1]
        }
        let wanted = query.lowercased()
        let exact = displays.filter { $0.name.lowercased() == wanted || $0.uuid.lowercased() == wanted }
        if exact.count == 1 { return exact[0] }
        let partial = displays.filter { $0.name.lowercased().contains(wanted) || $0.uuid.lowercased().contains(wanted) }
        switch partial.count {
        case 0: throw DisplayChoiceError.notFound(query)
        case 1: return partial[0]
        default: throw DisplayChoiceError.ambiguous(query, partial.map(\.name))
        }
    }

    /// The display's DDC channel, or an error naming the display.
    public static func ddc(of display: ExternalDisplay) throws -> DDCDisplay {
        guard let ddc = display.ddc else { throw DisplayChoiceError.noDDC(display.name) }
        return ddc
    }
}

public enum DisplayChoiceError: Error, Equatable, CustomStringConvertible {
    case noExternalDisplay
    case notFound(String)
    case ambiguous(String, [String])
    case severalDisplays([String])
    case noDDC(String)

    public var description: String {
        switch self {
        case .noExternalDisplay:
            return "no external display found"
        case .notFound(let query):
            return "no external display matches \"\(query)\"; see ddckeys list"
        case .ambiguous(let query, let names):
            return "\"\(query)\" matches several displays (\(names.joined(separator: ", "))); use the index or UUID from ddckeys list"
        case .severalDisplays(let names):
            return "several external displays (\(names.joined(separator: ", "))); move the pointer onto one or pick one with --display"
        case .noDDC(let name):
            return "\(name) does not offer DDC/CI on this connection"
        }
    }
}
