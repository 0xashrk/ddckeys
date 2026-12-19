import CoreGraphics
import DDCKeysCore
import DDCKit
import Foundation

/// Turns volume and mute key presses into DDC speaker-volume writes (VCP 0x62).
///
/// Some monitors, such as Samsung's S34C65xV, accept volume writes but never answer reads.
/// For those the last volume ddckeys set is remembered per monitor and used instead.
@MainActor
final class VolumeController {
    enum Key {
        case up, down, mute
    }

    var steps = 16
    var fineDivisor = 4
    private let queue: DispatchQueue
    private let hud: HUD
    private var levels: [CGDirectDisplayID: Level] = [:]
    private var waiting: [CGDirectDisplayID: [Press]] = [:]
    private let pendingWrites = PendingWrites()
    private let defaults = UserDefaults.standard

    /// Older levels read from the monitor are read again, in case its own buttons changed them.
    private static let maxAge: Duration = .seconds(10)
    /// Where a monitor that never answers reads starts, the first time.
    private static let unknownStart: UInt16 = 50

    private struct Level {
        var value: UInt16
        let maximum: UInt16
        var time: ContinuousClock.Instant
        /// False when the monitor does not answer reads, so the remembered value is all there is.
        let readable: Bool
        /// The volume to return to when unmuted; nil when not muted.
        var muted: UInt16?
    }

    private struct Press {
        let key: Key
        let fine: Bool
    }

    init(queue: DispatchQueue, hud: HUD) {
        self.queue = queue
        self.hud = hud
    }

    func press(_ display: ExternalDisplay, ddc: DDCDisplay, key: Key, fine: Bool) {
        let id = display.displayID
        let press = Press(key: key, fine: fine)
        if waiting[id] != nil {
            waiting[id]?.append(press)
        } else if let level = levels[id], !level.readable || ContinuousClock.now - level.time < Self.maxAge {
            apply([press], to: display, ddc: ddc, from: level)
        } else {
            waiting[id] = [press]
            queue.async {
                let result = Result { try ddc.get(.volume) }
                DispatchQueue.main.async { self.finishRead(display, ddc: ddc, result: result) }
            }
        }
    }

    func forgetLevels() {
        levels.removeAll()
    }

    private func finishRead(_ display: ExternalDisplay, ddc: DDCDisplay, result: Result<VCPValue, Error>) {
        let id = display.displayID
        let presses = waiting.removeValue(forKey: id) ?? []
        let level: Level
        switch result {
        case .success(let value) where value.maximum > 0:
            level = Level(value: value.current, maximum: value.maximum, time: .now, readable: true)
        case .success:
            log.error("Display \(id) reports a volume maximum of 0")
            return
        case .failure(let error):
            let remembered = remembered(display)
            log.notice("""
                Display \(id) did not answer a volume read (\(errorMessage(error), privacy: .public)); \
                using \(remembered ?? Self.unknownStart)
                """)
            level = Level(value: remembered ?? Self.unknownStart, maximum: 100, time: .now, readable: false)
        }
        apply(presses, to: display, ddc: ddc, from: level)
    }

    private func apply(_ presses: [Press], to display: ExternalDisplay, ddc: DDCDisplay, from level: Level) {
        var level = level
        for press in presses {
            switch press.key {
            case .mute:
                if let restore = level.muted {
                    level.value = restore
                    level.muted = nil
                } else {
                    level.muted = level.value
                    level.value = 0
                }
            case .up, .down:
                // Like macOS, a volume key unmutes, stepping from the volume before the mute.
                if let restore = level.muted {
                    level.value = restore
                    level.muted = nil
                }
                level.value = Brightness.step(
                    level.value, maximum: level.maximum, up: press.key == .up, steps: steps, fine: press.fine,
                    fineDivisor: fineDivisor)
            }
        }
        level.time = .now
        levels[display.displayID] = level
        defaults.set(Int(level.muted ?? level.value), forKey: Self.key(display))
        let muted = level.muted != nil || level.value == 0
        hud.show(
            displayID: display.displayID, image: muted ? .muted : .volume,
            chiclets: Brightness.chiclets(level.value, maximum: level.maximum))
        write(level.value, to: display.displayID, ddc: ddc)
    }

    private func write(_ value: UInt16, to id: CGDirectDisplayID, ddc: DDCDisplay) {
        guard pendingWrites.put(value, for: id) else { return }
        queue.async { [pendingWrites] in
            while let value = pendingWrites.take(id) {
                do {
                    // Some monitors, such as the Samsung S34C65xV, mute themselves at volume 0 and
                    // stay silent at any volume until told to unmute, so every audible write unmutes
                    // first. Monitors without the mute control ignore it.
                    if value > 0 { try? ddc.set(.audioMute, 2) }
                    try ddc.set(.volume, value)
                    log.debug("Display \(id): volume set to \(value)")
                } catch {
                    log.error("Setting volume of display \(id) failed: \(errorMessage(error), privacy: .public)")
                    DispatchQueue.main.async { self.levels[id] = nil }
                }
            }
        }
    }

    private func remembered(_ display: ExternalDisplay) -> UInt16? {
        (defaults.object(forKey: Self.key(display)) as? Int).map { UInt16(clamping: $0) }
    }

    /// The monitor's serial when it has one, so two of the same model keep their own volume.
    private static func key(_ display: ExternalDisplay) -> String {
        "volume.\(display.name).\(display.serial ?? display.uuid)"
    }
}
