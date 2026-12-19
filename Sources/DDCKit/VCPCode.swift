/// A MCCS VCP (Virtual Control Panel) feature code, such as 0x10 for luminance.
public struct VCPCode: Hashable, Sendable, CustomStringConvertible {
    public let rawValue: UInt8

    public init(_ rawValue: UInt8) { self.rawValue = rawValue }

    public static let luminance = VCPCode(0x10)
    public static let contrast = VCPCode(0x12)
    public static let colorPreset = VCPCode(0x14)
    public static let red = VCPCode(0x16)
    public static let green = VCPCode(0x18)
    public static let blue = VCPCode(0x1A)
    public static let input = VCPCode(0x60)
    public static let volume = VCPCode(0x62)
    /// Audio mute: 1 mutes, 2 unmutes.
    public static let audioMute = VCPCode(0x8D)
    public static let power = VCPCode(0xD6)
    public static let displayMode = VCPCode(0xDC)
    public static let firmware = VCPCode(0xC9)

    /// Canonical name followed by accepted aliases.
    static let names: [(code: VCPCode, names: [String])] = [
        (.luminance, ["luminance", "brightness", "l"]),
        (.contrast, ["contrast", "c"]),
        (.colorPreset, ["colorPreset", "preset-color", "color-preset"]),
        (.red, ["red", "r"]),
        (.green, ["green", "g"]),
        (.blue, ["blue", "b"]),
        (.input, ["input", "i"]),
        (.volume, ["volume", "v"]),
        (.audioMute, ["mute", "audioMute", "audio-mute"]),
        (.power, ["power", "standby"]),
        (.displayMode, ["displayMode", "display-mode"]),
        (.firmware, ["firmware"]),
    ]

    /// Parses a control name or alias ("brightness"), hex ("0xE2") or decimal ("16").
    public init?(parsing text: String) {
        let lowered = text.lowercased()
        if let match = Self.names.first(where: { $0.names.contains { $0.lowercased() == lowered } }) {
            self = match.code
        } else if lowered.hasPrefix("0x"), let value = UInt8(lowered.dropFirst(2), radix: 16) {
            self.init(value)
        } else if let value = UInt8(lowered) {
            self.init(value)
        } else {
            return nil
        }
    }

    /// Canonical name for well-known codes, nil for others.
    public var name: String? { Self.names.first { $0.code == self }?.names.first }

    public var description: String {
        if let name { return name }
        let hex = String(rawValue, radix: 16, uppercase: true)
        return "0x" + (hex.count == 1 ? "0" + hex : hex)
    }
}
