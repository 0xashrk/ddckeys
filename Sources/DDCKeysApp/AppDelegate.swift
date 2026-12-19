import AppKit
import DDCKeysCore
import DDCKit
import ServiceManagement
import os

let log = Logger(subsystem: "dev.ashrk.ddckeys", category: "app")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// All DDC I/O and display lookups run here, one at a time.
    private let ddcQueue = DispatchQueue(label: "dev.ashrk.ddckeys.ddc", qos: .userInitiated)
    private lazy var displays = DisplayRegistry(queue: ddcQueue)
    private let hud = HUD()
    private lazy var brightness = BrightnessController(queue: ddcQueue, hud: hud)
    private lazy var volume = VolumeController(queue: ddcQueue, hud: hud)
    private lazy var keyTap = KeyTap { [unowned self] key, pressed, flags in
        self.key(key, pressed: pressed, flags: flags)
    }
    private let hotKeys = HotKeys()
    private var config = Config()
    private let configPath = Config.defaultURL.path
    private var configStamp: FileStamp?
    /// Keys whose key-down was swallowed, so their key-up is too.
    private var swallowed: Set<KeyTap.Key> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        configStamp = FileStamp(path: configPath)
        reloadConfig()
        displays.onChange = { [unowned self] in
            brightness.forgetLevels()
            volume.forgetLevels()
        }
        displays.start()
        startKeyTap()
        watchConfig()
    }

    // MARK: Brightness and volume keys

    /// Returns true to swallow the key.
    private func key(_ key: KeyTap.Key, pressed: Bool, flags: CGEventFlags) -> Bool {
        guard pressed else { return swallowed.remove(key) != nil }
        guard case .step(let fine) = Brightness.keyAction(flags: flags), handle(key, fine: fine) else {
            swallowed.remove(key)
            return false
        }
        swallowed.insert(key)
        return true
    }

    /// Acts on the key; false leaves it to macOS.
    private func handle(_ key: KeyTap.Key, fine: Bool) -> Bool {
        switch key {
        case .brightnessUp, .brightnessDown:
            // Brightness follows the pointer: the display it is on.
            guard case .external(let id) = PointerTarget.current(), let ddc = displays.display(id)?.ddc else {
                return false
            }
            log.debug("Brightness \(key == .brightnessUp ? "up" : "down", privacy: .public) on display \(id)")
            brightness.press(id, ddc: ddc, up: key == .brightnessUp, fine: fine)
        case .volumeUp, .volumeDown, .mute:
            // Volume follows the sound: only a monitor's speakers that macOS cannot turn up or down.
            guard let output = AudioOutput.monitorWithoutVolume(),
                  let display = displays.externals.first(where: { $0.name == output && $0.ddc != nil }),
                  let ddc = display.ddc
            else { return false }
            let action: VolumeController.Key = key == .mute ? .mute : key == .volumeUp ? .up : .down
            log.debug("Volume \(String(describing: action), privacy: .public) on display \(display.displayID)")
            volume.press(display, ddc: ddc, key: action, fine: fine)
        }
        return true
    }

    private func startKeyTap() {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(prompt), keyTap.start() {
            log.info("Listening for brightness and volume keys")
            return
        }
        log.notice("Waiting for Accessibility permission")
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [unowned self] timer in
            MainActor.assumeIsolated {
                guard AXIsProcessTrusted(), keyTap.start() else { return }
                timer.invalidate()
                log.info("Accessibility granted; listening for brightness and volume keys")
            }
        }
    }

    // MARK: Config and presets

    private func watchConfig() {
        let timer = Timer(timeInterval: 2, repeats: true) { [unowned self] _ in
            MainActor.assumeIsolated {
                let stamp = FileStamp(path: configPath)
                guard stamp != configStamp else { return }
                configStamp = stamp
                reloadConfig()
            }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
    }

    private func reloadConfig() {
        do {
            config = try Config.load()
        } catch {
            log.error("Config: \(errorMessage(error), privacy: .public); keeping the previous settings")
            return
        }
        log.info("Loaded config with \(self.config.presets.count) presets")
        brightness.steps = config.brightnessSteps
        brightness.fineDivisor = config.fineStepDivisor
        volume.fineDivisor = config.fineStepDivisor
        hotKeys.set(config.presets.keys.sorted().compactMap { name in
            config.presets[name]?.hotkey.map { hotkey in (hotkey, { [unowned self] in applyPreset(name) }) }
        })
        updateLoginItem()
    }

    private func applyPreset(_ name: String) {
        guard let preset = config.presets[name] else { return }
        let display: ExternalDisplay
        let ddc: DDCDisplay
        do {
            display = try DisplayChoice.choose(preset.display, from: displays.externals, pointer: .current())
            ddc = try DisplayChoice.ddc(of: display)
        } catch {
            log.error("Preset \(name, privacy: .public): \(errorMessage(error), privacy: .public)")
            return
        }
        ddcQueue.async { [brightness] in
            do {
                try preset.apply(to: ddc)
                log.info("Applied preset \(name, privacy: .public) to \(display.name, privacy: .public)")
            } catch {
                log.error("Preset \(name, privacy: .public): \(errorMessage(error), privacy: .public)")
            }
            // A preset can change luminance directly or through a picture mode.
            DispatchQueue.main.async { brightness.forget(display.displayID) }
        }
    }

    private func updateLoginItem() {
        // SMAppService only works for an app bundle, not for `swift run`.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let service = SMAppService.mainApp
        do {
            switch (config.launchAtLogin, service.status) {
            case (true, .notRegistered), (true, .notFound):
                try service.register()
                log.info("Registered as a login item")
            case (true, .requiresApproval):
                log.notice("Login item needs approval in System Settings > General > Login Items")
            case (false, .enabled), (false, .requiresApproval):
                try service.unregister()
                log.info("Removed the login item")
            default:
                break
            }
        } catch {
            log.error("Login item: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Identifies a file version without reading it: modification time, size and inode.
struct FileStamp: Equatable {
    let seconds: Int
    let nanoseconds: Int
    let size: Int64
    let inode: UInt64

    /// nil when the file is missing.
    init?(path: String) {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        seconds = info.st_mtimespec.tv_sec
        nanoseconds = info.st_mtimespec.tv_nsec
        size = info.st_size
        inode = info.st_ino
    }
}
