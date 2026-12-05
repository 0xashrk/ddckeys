import Carbon.HIToolbox
import DDCKit
import Foundation
import Testing
@testable import DDCKeysCore

struct ConfigTests {
    func parse(_ json: String) throws -> Config {
        try Config.parse(Data(json.utf8))
    }

    @Test func missingFileGivesDefaults() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("config.json")
        #expect(try Config.load(from: url) == Config())
    }

    @Test func loadsFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        try Data(#"{"brightnessSteps": 32}"#.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try Config.load(from: url).brightnessSteps == 32)
    }

    @Test func parsesEverySetting() throws {
        let config = try parse("""
            {
              "brightnessSteps": 20,
              "fineStepDivisor": 2,
              "launchAtLogin": false,
              "presets": {
                "work": {"display": "AW3423", "set": {"colorPreset": "0x05", "brightness": 25}, "hotkey": "Ctrl+Opt+Cmd+1"},
                "night": {"set": {"0xE2": 11, "contrast": 60}}
              }
            }
            """)
        #expect(config.brightnessSteps == 20)
        #expect(config.fineStepDivisor == 2)
        #expect(config.launchAtLogin == false)
        let work = Preset(
            display: "AW3423", values: [.colorPreset: 5, .luminance: 25],
            hotkey: Hotkey(keyCode: UInt32(kVK_ANSI_1), modifiers: UInt32(controlKey | optionKey | cmdKey)))
        #expect(config.presets == ["work": work, "night": Preset(values: [VCPCode(0xE2): 11, .contrast: 60])])
    }

    @Test func emptyObjectGivesDefaults() throws {
        #expect(try parse("{}") == Config())
    }

    @Test func rejectsUnknownControl() {
        #expect(throws: ConfigError.unknownControl(preset: "work", control: "lumnance")) {
            try parse(#"{"presets": {"work": {"set": {"lumnance": 25}}}}"#)
        }
    }

    @Test func rejectsBadHotkey() {
        #expect(throws: ConfigError.badHotkey(preset: "work", .unknownPart("hyper", in: "hyper+1"))) {
            try parse(#"{"presets": {"work": {"set": {"luminance": 25}, "hotkey": "hyper+1"}}}"#)
        }
    }

    @Test func rejectsMisspeltSettings() {
        #expect(throws: ConfigError.unknownSetting("brightnesSteps")) {
            try parse(#"{"brightnesSteps": 8}"#)
        }
        #expect(throws: ConfigError.unknownSetting("presets.work.hotKey")) {
            try parse(#"{"presets": {"work": {"set": {"luminance": 25}, "hotKey": "cmd+1"}}}"#)
        }
    }

    @Test func rejectsResetCodes() {
        #expect(throws: ConfigError.resetControl(preset: "oops", control: "0x04")) {
            try parse(#"{"presets": {"oops": {"set": {"0x04": 1}}}}"#)
        }
    }

    @Test func rejectsTheSameControlTwice() {
        #expect(throws: ConfigError.duplicateControl(preset: "work", control: "luminance")) {
            try parse(#"{"presets": {"work": {"set": {"brightness": 25, "luminance": 30}}}}"#)
        }
    }

    @Test func rejectsEmptyPreset() {
        #expect(throws: ConfigError.emptyPreset("work")) {
            try parse(#"{"presets": {"work": {"set": {}}}}"#)
        }
    }

    @Test func rejectsSharedHotkey() {
        #expect(throws: ConfigError.sharedHotkey("ctrl+opt+cmd+1", presets: ["a", "b"])) {
            try parse("""
                {"presets": {
                  "a": {"set": {"luminance": 10}, "hotkey": "ctrl+opt+cmd+1"},
                  "b": {"set": {"luminance": 90}, "hotkey": "cmd+opt+ctrl+1"}
                }}
                """)
        }
    }

    @Test func rejectsOutOfRangeSettings() {
        #expect(throws: ConfigError.outOfRange("brightnessSteps", 1...100)) { try parse(#"{"brightnessSteps": 0}"#) }
        #expect(throws: ConfigError.outOfRange("fineStepDivisor", 1...16)) { try parse(#"{"fineStepDivisor": 64}"#) }
    }

    @Test func reportsBadValuesWithTheirPath() {
        for json in [
            #"{"presets": {"work": {"set": {"luminance": 70000}}}}"#,
            #"{"presets": {"work": {"set": {"luminance": "high"}}}}"#,
            #"{"presets": {"work": {"set": {"luminance": true}}}}"#,
        ] {
            #expect {
                try parse(json)
            } throws: { error in
                guard case .invalid(let message) = error as? ConfigError else { return false }
                return message.hasPrefix("presets.work.set.luminance")
            }
        }
    }

    @Test func reportsInvalidJSON() {
        #expect {
            try parse(#"{"brightnessSteps": }"#)
        } throws: { error in
            guard case .invalid(let message) = error as? ConfigError else { return false }
            return message.hasPrefix("not valid JSON")
        }
    }

    @Test func writesModesFirstAndInputLast() {
        let preset = Preset(values: [.input: 0x0F, .luminance: 25, .colorPreset: 5, VCPCode(0xE2): 11, .contrast: 60])
        #expect(preset.writes.map(\.code) == [.colorPreset, VCPCode(0xE2), .luminance, .contrast, .input])
    }

    @Test func appliesInWriteOrderAndNamesTheFailingControl() throws {
        let transport = RecordingTransport(failAfter: 2)
        let ddc = DDCDisplay(transport: transport, readDelay: .zero, retries: 0)
        let preset = Preset(values: [.luminance: 25, .colorPreset: 5, .contrast: 60])
        #expect {
            try preset.apply(to: ddc)
        } throws: { error in
            (error as? ControlFailure)?.code == .contrast
        }
        // A set request is [length, 0x03, code, high, low, checksum].
        #expect(transport.writes.map { $0[2] } == [0x14, 0x10, 0x12])
        #expect(transport.writes.map { $0[4] } == [5, 25, 60])
    }
}

/// Records writes and fails every write after the first `failAfter`.
final class RecordingTransport: DDCTransport, @unchecked Sendable {
    private(set) var writes: [[UInt8]] = []
    let failAfter: Int

    init(failAfter: Int = .max) { self.failAfter = failAfter }

    func write(_ bytes: [UInt8]) throws {
        writes.append(bytes)
        if writes.count > failAfter { throw DDCError.transport(-1) }
    }

    func read(count: Int) throws -> [UInt8] { throw DDCError.noReply }
}
