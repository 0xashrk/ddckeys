import AppKit
import DDCKit

/// External displays and their DDC channels, looked up again after display changes and wake.
@MainActor
final class DisplayRegistry {
    private(set) var externals: [ExternalDisplay] = []
    /// Called when displays may have changed, so cached levels can be dropped.
    var onChange: (() -> Void)?
    private let queue: DispatchQueue
    private var pendingRefresh: DispatchWorkItem?

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    func start() {
        refresh()
        CGDisplayRegisterReconfigurationCallback({ _, flags, userInfo in
            guard !flags.contains(.beginConfigurationFlag), let userInfo else { return }
            let registry = Unmanaged<DisplayRegistry>.fromOpaque(userInfo).takeUnretainedValue()
            DispatchQueue.main.async { registry.scheduleRefresh() }
        }, Unmanaged.passUnretained(self).toOpaque())
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [unowned self] _ in
                MainActor.assumeIsolated { scheduleRefresh() }
            }
        }
    }

    func display(_ id: CGDirectDisplayID) -> ExternalDisplay? {
        externals.first { $0.displayID == id }
    }

    /// Display changes come in bursts and DDC needs a moment after wake, so wait for quiet.
    private func scheduleRefresh() {
        onChange?()
        pendingRefresh?.cancel()
        let refresh = DispatchWorkItem { [unowned self] in self.refresh() }
        pendingRefresh = refresh
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: refresh)
    }

    private func refresh() {
        queue.async { [unowned self] in
            let found = DisplayLocator.externalDisplays()
            DispatchQueue.main.async {
                self.externals = found
                self.onChange?()
                let names = found.map { "\($0.name) (\($0.ddc == nil ? "no DDC" : "DDC"))" }.joined(separator: ", ")
                log.info("External displays: \(names.isEmpty ? "none" : names, privacy: .public)")
            }
        }
    }
}
