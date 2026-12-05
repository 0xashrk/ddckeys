import AppKit

/// An event tap that sees brightness keys before macOS acts on them. Needs Accessibility.
@MainActor
final class KeyTap {
    /// `up` is the brightness-up key; `pressed` is false on key-up. Returns true to swallow.
    typealias Handler = (_ up: Bool, _ pressed: Bool, _ flags: CGEventFlags) -> Bool

    private let handler: Handler
    private var port: CFMachPort?

    /// NX_SYSDEFINED: media and brightness keys arrive as system-defined events.
    private static let systemDefined: UInt32 = 14
    /// NX_SUBTYPE_AUX_CONTROL_BUTTONS.
    private static let auxControlButtons: Int16 = 8
    /// NX_KEYTYPE_BRIGHTNESS_UP and NX_KEYTYPE_BRIGHTNESS_DOWN.
    private static let brightnessUp = 2, brightnessDown = 3
    /// Some keyboards send brightness as plain key codes instead.
    private static let brightnessUpKeyCode: Int64 = 144, brightnessDownKeyCode: Int64 = 145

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
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            guard code == Self.brightnessUpKeyCode || code == Self.brightnessDownKeyCode else { return false }
            return handler(code == Self.brightnessUpKeyCode, type == .keyDown, event.flags)
        default:
            guard type.rawValue == Self.systemDefined, let system = NSEvent(cgEvent: event),
                  system.subtype.rawValue == Self.auxControlButtons
            else { return false }
            // data1: key type in bits 16–31, key state (0x0A down, 0x0B up) in bits 8–15.
            let keyType = (system.data1 >> 16) & 0xFFFF
            guard keyType == Self.brightnessUp || keyType == Self.brightnessDown else { return false }
            return handler(keyType == Self.brightnessUp, (system.data1 >> 8) & 0xFF == 0x0A, event.flags)
        }
    }
}
