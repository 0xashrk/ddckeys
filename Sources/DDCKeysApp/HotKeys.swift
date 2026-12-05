import Carbon.HIToolbox
import DDCKeysCore

/// Global hotkeys through Carbon's RegisterEventHotKey, which needs no permission.
@MainActor
final class HotKeys {
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?
    /// "DDCK", tagging this app's hotkeys.
    private static let signature: OSType = 0x4444_434B

    /// Replaces every registered hotkey.
    func set(_ bindings: [(Hotkey, () -> Void)]) {
        installHandler()
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        actions.removeAll()
        for (index, (hotkey, action)) in bindings.enumerated() {
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(index + 1))
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(hotkey.keyCode, hotkey.modifiers, id, GetEventDispatcherTarget(), 0, &ref)
            guard status == noErr, let ref else {
                log.error("Could not register hotkey \(hotkey.description, privacy: .public) (OSStatus \(status))")
                continue
            }
            refs.append(ref)
            actions[id.id] = action
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData in
            var id = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == HotKeys.signature, let userData else { return OSStatus(eventNotHandledErr) }
            let hotKeys = Unmanaged<HotKeys>.fromOpaque(userData).takeUnretainedValue()
            MainActor.assumeIsolated { hotKeys.actions[id.id]?() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status != noErr { log.error("Could not install the hotkey handler (OSStatus \(status))") }
    }
}
