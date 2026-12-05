import DDCKeysCore
import DDCKit
import Foundation

let usage = """
    Usage: ddckeys [--display <index|name|uuid>] [--force] <command>

    Commands:
      list                     List external displays
      caps                     Show the display's capabilities
      get <control>            Print the current value and the maximum
      set <control> <value>    Set a value, in decimal or 0x hex
      chg <control> <±delta>   Change a value by a delta, kept within 0 and the maximum
      presets                  List the presets in ~/.config/ddckeys/config.json
      preset <name>            Apply a preset

    Controls: luminance (or brightness), contrast, colorPreset, red, green, blue,
    input, volume, power, displayMode, or any VCP code such as 0x10.

    Options:
      --display <d>  An index from `ddckeys list`, or a name or UUID substring.
                     Default: the external display under the pointer, else the
                     only external display with DDC.
      --force        Allow set and chg to write the reset codes 0x04, 0x05 and 0x08.
      -h, --help     Show this help.
    """

struct UsageError: Error {
    let message: String
}

struct Options {
    var display: String?
    var force = false
}

func run(_ arguments: [String]) throws {
    var options = Options()
    var words: [String] = []
    var rest = arguments[...]
    while let argument = rest.popFirst() {
        switch argument {
        case "-h", "--help":
            print(usage)
            return
        case "--force":
            options.force = true
        case "--display", "-d":
            guard let value = rest.popFirst() else { throw UsageError(message: "--display needs a value") }
            options.display = value
        case _ where argument.hasPrefix("--display="):
            options.display = String(argument.dropFirst("--display=".count))
        case _ where argument.hasPrefix("--"):
            throw UsageError(message: "unknown option \(argument)")
        default:
            words.append(argument)
        }
    }
    guard let command = words.first else {
        throw UsageError(message: "no command given\n\n\(usage)")
    }
    let args = Array(words.dropFirst())

    switch command {
    case "help":
        try expect(args, [])
        print(usage)
    case "list":
        try expect(args, [])
        list()
    case "caps":
        try expect(args, [])
        try caps(ddc(options))
    case "get":
        try expect(args, ["control"])
        let value = try ddc(options).get(control(args[0]))
        print("\(value.current) (max \(value.maximum))")
    case "set":
        try expect(args, ["control", "value"])
        let code = try control(args[0], force: options.force)
        guard let value = parseControlValue(args[1]) else {
            throw UsageError(message: "\"\(args[1])\" is not a value from 0 to 65535")
        }
        try ddc(options).set(code, value)
    case "chg":
        try expect(args, ["control", "delta"])
        let code = try control(args[0], force: options.force)
        guard let delta = Int(args[1]) else { throw UsageError(message: "\"\(args[1])\" is not a delta such as +10 or -5") }
        try change(ddc(options), code, by: delta)
    case "presets":
        try expect(args, [])
        try presets()
    case "preset":
        try expect(args, ["name"])
        try applyPreset(args[0], options)
    default:
        throw UsageError(message: "unknown command \"\(command)\"; see ddckeys --help")
    }
}

func expect(_ args: [String], _ names: [String]) throws {
    if args.count < names.count {
        throw UsageError(message: "missing <\(names[args.count])>; see ddckeys --help")
    }
    if args.count > names.count {
        throw UsageError(message: "unexpected argument \"\(args[names.count])\"")
    }
}

func control(_ text: String, force: Bool = false) throws -> VCPCode {
    guard let code = VCPCode(parsing: text) else {
        throw UsageError(message: "unknown control \"\(text)\"; use a name such as luminance or a code such as 0x10")
    }
    if VCPCode.resets.contains(code), !force {
        throw UsageError(message: "\(code) is a reset code; add --force to write it")
    }
    return code
}

func ddc(_ options: Options) throws -> DDCDisplay {
    let display = try DisplayChoice.choose(
        options.display, from: DisplayLocator.externalDisplays(), pointer: .current())
    return try DisplayChoice.ddc(of: display)
}

func hex<T: BinaryInteger>(_ value: T) -> String {
    let digits = String(value, radix: 16, uppercase: true)
    return "0x" + (digits.count % 2 == 1 ? "0" : "") + digits
}

func list() {
    let displays = DisplayLocator.externalDisplays()
    guard !displays.isEmpty else {
        printError("no external displays")
        return
    }
    let pointer = PointerTarget.current()
    for (index, display) in displays.enumerated() {
        var fields = ["\(index + 1)", display.name, display.uuid]
        if let serial = display.serial { fields.append("serial \(serial)") }
        fields.append(display.ddc == nil ? "no DDC" : "DDC")
        if pointer == .external(display.displayID) { fields.append("under pointer") }
        print(fields.joined(separator: "  "))
    }
}

func caps(_ ddc: DDCDisplay) throws {
    let caps = try ddc.capabilities()
    print("model: \(caps.model ?? "unknown")")
    print("MCCS: \(caps.mccsVersion ?? "unknown")")
    for code in caps.codes.keys.sorted() {
        var line = hex(code)
        if let name = VCPCode(code).name { line += " \(name)" }
        if let values = caps.codes[code], !values.isEmpty {
            line += ": " + values.map { hex($0) }.joined(separator: " ")
        }
        print(line)
    }
    print("raw: \(caps.raw)")
}

func change(_ ddc: DDCDisplay, _ code: VCPCode, by delta: Int) throws {
    let value = try ddc.get(code)
    // Controls with a list of values, such as input, report no useful maximum.
    guard value.maximum > 0 else { throw UsageError(message: "\(code) reports no maximum; use set") }
    let target = UInt16(min(max(Int(value.current) + delta, 0), Int(value.maximum)))
    try ddc.set(code, target)
    print("\(target) (max \(value.maximum))")
}

func loadConfig() throws -> Config {
    do {
        return try Config.load()
    } catch {
        throw UsageError(message: "\(configPath): \(errorMessage(error))")
    }
}

let configPath = (Config.defaultURL.path as NSString).abbreviatingWithTildeInPath

func presets() throws {
    let config = try loadConfig()
    guard !config.presets.isEmpty else {
        printError("no presets in \(configPath)")
        return
    }
    for name in config.presets.keys.sorted() {
        let preset = config.presets[name]!
        var line = "\(name): " + preset.writes.map { "\($0.code)=\($0.value)" }.joined(separator: " ")
        if let display = preset.display { line += "  display \(display)" }
        if let hotkey = preset.hotkey { line += "  hotkey \(hotkey)" }
        print(line)
    }
}

func applyPreset(_ name: String, _ options: Options) throws {
    guard let preset = try loadConfig().presets[name] else {
        throw UsageError(message: "no preset named \"\(name)\"; see ddckeys presets")
    }
    let display = try DisplayChoice.choose(
        options.display ?? preset.display, from: DisplayLocator.externalDisplays(), pointer: .current())
    try preset.apply(to: DisplayChoice.ddc(of: display))
}

func printError(_ message: String) {
    FileHandle.standardError.write(Data("ddckeys: \(message)\n".utf8))
}

do {
    try run(Array(CommandLine.arguments.dropFirst()))
} catch let error as UsageError {
    printError(error.message)
    exit(2)
} catch {
    printError(errorMessage(error))
    exit(1)
}
