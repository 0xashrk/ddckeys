import CoreGraphics

public enum Brightness {
    /// The next value up or down on an even grid of `steps` points from 0 to `maximum`
    /// (`steps × fineDivisor` points when fine). A value between grid points moves to the
    /// nearest point in that direction, as macOS does, so every press changes the value
    /// unless it is already at 0 or `maximum`.
    public static func step(
        _ current: UInt16, maximum: UInt16, up: Bool, steps: Int, fine: Bool = false, fineDivisor: Int = 4
    ) -> UInt16 {
        let top = Int(maximum)
        let value = min(Int(current), top)
        let count = max(1, steps * (fine ? fineDivisor : 1))
        let point = { (index: Int) in (2 * index * top + count) / (2 * count) }
        if up {
            return UInt16((0...count).lazy.map(point).first { $0 > value } ?? top)
        }
        return UInt16((0...count).reversed().lazy.map(point).first { $0 < value } ?? 0)
    }

    /// HUD fill from 0 to 16 chiclets, in quarter chiclets like macOS's Option+Shift steps.
    public static func chiclets(_ value: UInt16, maximum: UInt16) -> Double {
        guard maximum > 0 else { return 0 }
        let fraction = Double(min(value, maximum)) / Double(maximum)
        return (fraction * 64).rounded() / 4
    }

    public enum KeyAction: Equatable, Sendable {
        case step(fine: Bool)
        /// Leave the key to macOS.
        case passThrough
    }

    /// What a brightness key press with these modifiers does on an external display.
    /// Option+Shift gives fine steps. macOS uses Option alone to open Displays settings and
    /// owns Command and Control combinations, so those pass through. Caps Lock and Fn are ignored.
    public static func keyAction(flags: CGEventFlags) -> KeyAction {
        if flags.contains(.maskCommand) || flags.contains(.maskControl) { return .passThrough }
        if flags.contains(.maskAlternate) {
            return flags.contains(.maskShift) ? .step(fine: true) : .passThrough
        }
        return .step(fine: false)
    }
}
