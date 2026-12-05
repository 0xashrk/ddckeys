import AppKit
import DDCKit

/// External displays and their DDC channels, looked up again after display changes and wake.
@MainActor
final class DisplayRegistry {
    private(set) var externals: [ExternalDisplay] = []
    /// Called when displays may have changed, so cached levels can be dropped.
    var onChange: (() -> Void)?
    private let queue: DispatchQueue
    private var pendingScan: DispatchWorkItem?
    /// Scans in a row while some external display still has no DDC channel.
    private static let maxScans = 4

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    func start() {
        scan(attempt: 1)
        CGDisplayRegisterReconfigurationCallback({ _, flags, userInfo in
            guard !flags.contains(.beginConfigurationFlag), let userInfo else { return }
            let registry = Unmanaged<DisplayRegistry>.fromOpaque(userInfo).takeUnretainedValue()
            DispatchQueue.main.async { registry.displaysChanged() }
        }, Unmanaged.passUnretained(self).toOpaque())
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [unowned self] _ in
                MainActor.assumeIsolated { displaysChanged() }
            }
        }
    }

    func display(_ id: CGDirectDisplayID) -> ExternalDisplay? {
        externals.first { $0.displayID == id }
    }

    /// Display changes come in bursts and DDC needs a moment after wake, so wait for quiet.
    private func displaysChanged() {
        onChange?()
        scheduleScan(after: 1.5, attempt: 1)
    }

    private func scheduleScan(after seconds: Double, attempt: Int) {
        pendingScan?.cancel()
        let scan = DispatchWorkItem { [unowned self] in self.scan(attempt: attempt) }
        pendingScan = scan
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: scan)
    }

    private func scan(attempt: Int) {
        queue.async { [unowned self] in
            let found = DisplayLocator.externalDisplays()
            DispatchQueue.main.async {
                self.externals = found
                self.onChange?()
                let names = found.map { "\($0.name) (\($0.ddc == nil ? "no DDC" : "DDC"))" }.joined(separator: ", ")
                log.info("External displays: \(names.isEmpty ? "none" : names, privacy: .public)")
                // A display's DDC service can appear after the display itself, as after wake.
                if found.contains(where: { $0.ddc == nil }), attempt < Self.maxScans {
                    self.scheduleScan(after: 2, attempt: attempt + 1)
                }
            }
        }
    }
}
