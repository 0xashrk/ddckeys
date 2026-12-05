import DDCKit
import Foundation

/// Settings from `~/.config/ddckeys/config.json`. Every setting is optional in the file.
public struct Config: Equatable, Sendable {
    /// Brightness key steps from 0 to the maximum; macOS uses 16.
    public var brightnessSteps = 16
    /// Option+Shift divides a step by this; macOS uses 4.
    public var fineStepDivisor = 4
    public var launchAtLogin = true
    public var presets: [String: Preset] = [:]

    public init(
        brightnessSteps: Int = 16, fineStepDivisor: Int = 4, launchAtLogin: Bool = true,
        presets: [String: Preset] = [:]
    ) {
        self.brightnessSteps = brightnessSteps
        self.fineStepDivisor = fineStepDivisor
        self.launchAtLogin = launchAtLogin
        self.presets = presets
    }

    /// `~/.config/ddckeys/config.json`. XDG_CONFIG_HOME is ignored so the app, which launchd
    /// starts without the shell's environment, and the CLI read the same file.
    public static let defaultURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/ddckeys/config.json")

    /// Reads and validates the config. A missing file gives the defaults.
    public static func load(from url: URL = defaultURL) throws -> Config {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Config()
        }
        return try parse(data)
    }

    public static func parse(_ data: Data) throws -> Config {
        do {
            return try JSONDecoder().decode(Config.self, from: data)
        } catch let error as DecodingError {
            throw ConfigError.invalid(describe(error))
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        /// Prefixes the setting's path, such as "presets.work.set".
        func at(_ context: DecodingError.Context, _ message: String) -> String {
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return path.isEmpty ? message : "\(path): \(message)"
        }
        switch error {
        case .keyNotFound(let key, let context):
            return at(context, "\"\(key.stringValue)\" is missing")
        case .dataCorrupted(let context) where context.codingPath.isEmpty:
            let detail = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            return "not valid JSON" + (detail.map { ": \($0)" } ?? "")
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            return at(context, context.debugDescription)
        @unknown default:
            return error.localizedDescription
        }
    }
}

extension Config: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case brightnessSteps, fineStepDivisor, launchAtLogin, presets
    }

    public init(from decoder: Decoder) throws {
        try rejectUnknownKeys(decoder, CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        brightnessSteps = try container.decodeIfPresent(Int.self, forKey: .brightnessSteps) ?? 16
        fineStepDivisor = try container.decodeIfPresent(Int.self, forKey: .fineStepDivisor) ?? 4
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? true
        presets = try container.decodeIfPresent([String: Preset].self, forKey: .presets) ?? [:]

        guard (1...100).contains(brightnessSteps) else { throw ConfigError.outOfRange("brightnessSteps", 1...100) }
        guard (1...16).contains(fineStepDivisor) else { throw ConfigError.outOfRange("fineStepDivisor", 1...16) }
        var owners: [Hotkey: [String]] = [:]
        for (name, preset) in presets {
            if let hotkey = preset.hotkey { owners[hotkey, default: []].append(name) }
        }
        if let shared = owners.filter({ $0.value.count > 1 }).min(by: { $0.key.description < $1.key.description }) {
            throw ConfigError.sharedHotkey(shared.key.description, presets: shared.value.sorted())
        }
    }
}

/// Several VCP values written together, optionally on a global hotkey.
public struct Preset: Equatable, Sendable {
    /// Name or UUID substring of the target display; nil means the display under the pointer.
    public var display: String?
    public var values: [VCPCode: UInt16]
    public var hotkey: Hotkey?

    public init(display: String? = nil, values: [VCPCode: UInt16], hotkey: Hotkey? = nil) {
        self.display = display
        self.values = values
        self.hotkey = hotkey
    }

    /// Values in the order they are written: picture modes first, because switching a mode can
    /// restore that mode's own brightness; then levels; then input and power, after which the
    /// display may stop answering on this connection.
    public var writes: [(code: VCPCode, value: UInt16)] {
        values.sorted { (Self.rank($0.key), $0.key.rawValue) < (Self.rank($1.key), $1.key.rawValue) }
            .map { (code: $0.key, value: $0.value) }
    }

    /// Writes every value in `writes` order, stopping at the first failure.
    public func apply(to ddc: DDCDisplay) throws {
        for (code, value) in writes {
            do {
                try ddc.set(code, value)
            } catch {
                throw ControlFailure(code: code, underlying: error)
            }
        }
    }

    private static func rank(_ code: VCPCode) -> Int {
        switch code {
        case .colorPreset, .displayMode: return 0
        case .input, .power: return 2
        default: return code.rawValue >= 0xE0 ? 0 : 1
        }
    }
}

extension Preset: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case display, set, hotkey
    }

    public init(from decoder: Decoder) throws {
        let name = decoder.codingPath.last?.stringValue ?? ""
        try rejectUnknownKeys(decoder, CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        display = try container.decodeIfPresent(String.self, forKey: .display)

        let raw = try container.decode([String: ControlValue].self, forKey: .set)
        guard !raw.isEmpty else { throw ConfigError.emptyPreset(name) }
        values = [:]
        for control in raw.keys.sorted() {
            guard let code = VCPCode(parsing: control) else {
                throw ConfigError.unknownControl(preset: name, control: control)
            }
            guard !VCPCode.resets.contains(code) else {
                throw ConfigError.resetControl(preset: name, control: control)
            }
            guard values.updateValue(raw[control]!.value, forKey: code) == nil else {
                throw ConfigError.duplicateControl(preset: name, control: code.description)
            }
        }

        if let text = try container.decodeIfPresent(String.self, forKey: .hotkey) {
            do {
                hotkey = try Hotkey(parsing: text)
            } catch let error as HotkeyError {
                throw ConfigError.badHotkey(preset: name, error)
            }
        } else {
            hotkey = nil
        }
    }
}

extension VCPCode {
    /// Factory reset (0x04), brightness and contrast reset (0x05) and colour reset (0x08).
    public static let resets: Set<VCPCode> = [VCPCode(0x04), VCPCode(0x05), VCPCode(0x08)]
}

/// Parses a VCP value written as decimal ("11") or hex ("0x0B").
public func parseControlValue(_ text: String) -> UInt16? {
    let lowered = text.lowercased()
    return lowered.hasPrefix("0x") ? UInt16(lowered.dropFirst(2), radix: 16) : UInt16(lowered)
}

/// A preset value: a JSON number, or a string in decimal or hex.
private struct ControlValue: Decodable {
    let value: UInt16

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            guard let value = parseControlValue(text) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "\"\(text)\" is not a value from 0 to 65535 (decimal or 0x hex)")
            }
            self.value = value
            return
        }
        let number = try container.decode(Int.self)
        guard let value = UInt16(exactly: number) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\(number) is not from 0 to 65535")
        }
        self.value = value
    }
}

public enum ConfigError: Error, Equatable, CustomStringConvertible {
    case invalid(String)
    case unknownSetting(String)
    case outOfRange(String, ClosedRange<Int>)
    case emptyPreset(String)
    case unknownControl(preset: String, control: String)
    case resetControl(preset: String, control: String)
    case duplicateControl(preset: String, control: String)
    case badHotkey(preset: String, HotkeyError)
    case sharedHotkey(String, presets: [String])

    public var description: String {
        switch self {
        case .invalid(let detail):
            return detail
        case .unknownSetting(let path):
            return "unknown setting \"\(path)\""
        case .outOfRange(let name, let range):
            return "\(name) must be from \(range.lowerBound) to \(range.upperBound)"
        case .emptyPreset(let preset):
            return "preset \"\(preset)\" sets no controls"
        case .unknownControl(let preset, let control):
            return "preset \"\(preset)\": unknown control \"\(control)\"; use a name such as luminance or a code such as 0x10"
        case .resetControl(let preset, let control):
            return "preset \"\(preset)\": \(control) is a reset code, which presets may not write"
        case .duplicateControl(let preset, let control):
            return "preset \"\(preset)\" sets \(control) twice"
        case .badHotkey(let preset, let error):
            return "preset \"\(preset)\": \(error)"
        case .sharedHotkey(let hotkey, let presets):
            return "presets \(presets.map { "\"\($0)\"" }.joined(separator: " and ")) share the hotkey \(hotkey)"
        }
    }
}

private struct AnyKey: CodingKey {
    let stringValue: String
    init(stringValue: String) { self.stringValue = stringValue }
    var intValue: Int? { nil }
    init?(intValue: Int) { nil }
}

/// JSONDecoder ignores unknown keys; a misspelt setting should fail loudly instead.
private func rejectUnknownKeys<Keys: CodingKey & CaseIterable>(_ decoder: Decoder, _: Keys.Type) throws {
    let known = Set(Keys.allCases.map(\.stringValue))
    let present = try decoder.container(keyedBy: AnyKey.self).allKeys.map(\.stringValue)
    if let unknown = present.sorted().first(where: { !known.contains($0) }) {
        throw ConfigError.unknownSetting((decoder.codingPath.map(\.stringValue) + [unknown]).joined(separator: "."))
    }
}
