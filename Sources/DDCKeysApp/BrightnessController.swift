import CoreGraphics
import DDCKeysCore
import DDCKit
import Foundation

/// Turns brightness key presses into DDC luminance writes. Levels are cached so a press shows
/// the HUD at once; writes go out on the DDC queue, and a burst of presses becomes one write.
@MainActor
final class BrightnessController {
    var steps = 16
    var fineDivisor = 4
    private let queue: DispatchQueue
    private let hud: HUD
    private var levels: [CGDirectDisplayID: Level] = [:]
    /// Presses that arrived while the display's level was being read.
    private var waiting: [CGDirectDisplayID: [Press]] = [:]
    private let pendingWrites = PendingWrites()

    /// Older cached levels are read again, in case the monitor's own buttons changed them.
    private static let maxAge: Duration = .seconds(10)

    private struct Level {
        var value: UInt16
        let maximum: UInt16
        var time: ContinuousClock.Instant
    }

    private struct Press {
        let up: Bool
        let fine: Bool
    }

    init(queue: DispatchQueue, hud: HUD) {
        self.queue = queue
        self.hud = hud
    }

    func press(_ id: CGDirectDisplayID, ddc: DDCDisplay, up: Bool, fine: Bool) {
        let press = Press(up: up, fine: fine)
        if waiting[id] != nil {
            waiting[id]?.append(press)
        } else if let level = levels[id], ContinuousClock.now - level.time < Self.maxAge {
            apply([press], to: id, ddc: ddc, from: level)
        } else {
            waiting[id] = [press]
            queue.async {
                let result = Result { try ddc.get(.luminance) }
                DispatchQueue.main.async { self.finishRead(id, ddc: ddc, result: result) }
            }
        }
    }

    func forget(_ id: CGDirectDisplayID) {
        levels[id] = nil
    }

    func forgetLevels() {
        levels.removeAll()
    }

    private func finishRead(_ id: CGDirectDisplayID, ddc: DDCDisplay, result: Result<VCPValue, Error>) {
        let presses = waiting.removeValue(forKey: id) ?? []
        switch result {
        case .success(let value) where value.maximum > 0:
            apply(presses, to: id, ddc: ddc, from: Level(value: value.current, maximum: value.maximum, time: .now))
        case .success:
            log.error("Display \(id) reports a luminance maximum of 0")
        case .failure(let error):
            log.error("Reading luminance of display \(id) failed: \(errorMessage(error), privacy: .public)")
        }
    }

    private func apply(_ presses: [Press], to id: CGDirectDisplayID, ddc: DDCDisplay, from level: Level) {
        var level = level
        for press in presses {
            level.value = Brightness.step(
                level.value, maximum: level.maximum, up: press.up, steps: steps, fine: press.fine,
                fineDivisor: fineDivisor)
        }
        level.time = .now
        levels[id] = level
        hud.show(displayID: id, chiclets: Brightness.chiclets(level.value, maximum: level.maximum))
        write(level.value, to: id, ddc: ddc)
    }

    private func write(_ value: UInt16, to id: CGDirectDisplayID, ddc: DDCDisplay) {
        // A write already queued for this display will pick up the new value.
        guard pendingWrites.put(value, for: id) else { return }
        queue.async { [pendingWrites] in
            while let value = pendingWrites.take(id) {
                do {
                    try ddc.set(.luminance, value)
                    log.debug("Display \(id): luminance set to \(value)")
                } catch {
                    log.error("Setting luminance of display \(id) failed: \(errorMessage(error), privacy: .public)")
                    DispatchQueue.main.async { self.forget(id) }
                }
            }
        }
    }
}

/// The latest value waiting to be written, per display, so a burst of presses becomes one write.
final class PendingWrites: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [CGDirectDisplayID: UInt16] = [:]

    /// Stores the value; true when none was waiting, so the caller must queue a write.
    func put(_ value: UInt16, for id: CGDirectDisplayID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return values.updateValue(value, forKey: id) == nil
    }

    func take(_ id: CGDirectDisplayID) -> UInt16? {
        lock.lock()
        defer { lock.unlock() }
        return values.removeValue(forKey: id)
    }
}
