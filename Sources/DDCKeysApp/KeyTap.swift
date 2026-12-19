import AppKit

/// An event tap that sees brightness and volume keys before macOS acts on them. Needs Accessibility.
@MainActor
final class KeyTap {
    enum Key: Hashable {
        case brightnessUp, brightnessDown, volumeUp, volumeDown, mute
    }

    /// `pressed` is false on key-up. Returns true to swallow.
    typealias Handler = (_ key: Key, _ pressed: Bool, _ flags: CGEventFlags) -> Bool

    private let handler: Handler
    private var port: CFMachPort?

    /// NX_SYSDEFINED: media and brightness keys arrive as system-defined events.
    private static let systemDefined: UInt32 = 14
    /// NX_SUBTYPE_AUX_CONTROL_BUTTONS.
    private static let auxControlButtons: Int16 = 8
    /// NX_KEYTYPE_SOUND_UP, SOUND_DOWN, BRIGHTNESS_UP, BRIGHTNESS_DOWN and MUTE.
    private static let auxKeys: [Int: Key] = [0: .volumeUp, 1: .volumeDown, 2: .brightnessUp, 3: .brightnessDown, 7: .mute]
    /// Some keyboards send these as plain key codes instead.
    private static let keyCodes: [Int64: Key] = [
        144: .brightnessUp, 145: .brightnessDown, 72: .volumeUp, 73: .volumeDown, 74: .mute,
    ]

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    /// Creates the tap; false when macOS refuses, usually for lack of Accessibility permission.
    func start() -> Bool {
        if port != nil { return true }
        let mask: CGEventMask = 1 << Self.systemDefined
            | 1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue
        // The HID tap sees events before session-level taps, such as MonitorControl's.
        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                let tap = Unmanaged<KeyTap>.fromOpaque(userInfo!).takeUnretainedValue()
                let swallow = MainActor.assumeIsolated { tap.handle(type, event) }
                return swallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        self.port = port
        return true
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            log.notice("Event tap was disabled (\(type.rawValue)); enabling it again")
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        case .keyDown, .keyUp:
            guard let key = Self.keyCodes[event.getIntegerValueField(.keyboardEventKeycode)] else { return false }
            return handler(key, type == .keyDown, event.flags)
        default:
            guard type.rawValue == Self.systemDefined, let system = NSEvent(cgEvent: event),
                  system.subtype.rawValue == Self.auxControlButtons
            else { return false }
            // data1: key type in bits 16–31, key state (0x0A down, 0x0B up) in bits 8–15.
            guard let key = Self.auxKeys[(system.data1 >> 16) & 0xFFFF] else { return false }
            return handler(key, (system.data1 >> 8) & 0xFF == 0x0A, event.flags)
        }
    }
}
