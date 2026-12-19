import AppKit

/// The XPC interface of OSDUIHelper, the process that draws macOS's classic brightness and volume HUD.
/// Internal on purpose: while it was private, casting the XPC proxy to it crashed the release build
/// (null type metadata).
@objc(OSDUIHelperProtocol)
protocol OSDUIHelper {
    func showImage(
        _ image: Int64, onDisplayID displayID: UInt32, priority: UInt32, msecUntilFade: UInt32,
        filledChiclets: UInt32, totalChiclets: UInt32, locked: Bool)
}

/// Shows the classic macOS brightness or volume HUD on a given display.
///
/// It talks to OSDUIHelper over XPC. The private OSDManager class used to forward to it, but
/// since macOS 26 OSDManager no longer shows the level it is given, so MonitorControl 4.4
/// switched to this connection too. When OSDUIHelper cannot be reached, a look-alike panel is
/// drawn instead.
@MainActor
final class HUD {
    private var connection: NSXPCConnection?
    private var helperMissing = false
    private lazy var panel = HUDPanel()

    /// OSDUIHelper image numbers, with the SF Symbol the look-alike panel draws instead.
    enum Image: Int64 {
        case brightness = 1, volume = 3, muted = 4

        var symbol: String {
            switch self {
            case .brightness: "sun.max"
            case .volume: "speaker.wave.3"
            case .muted: "speaker.slash"
            }
        }
    }

    /// 0x1F4 is the priority macOS's own brightness HUD uses.
    private static let priority: UInt32 = 0x1F4, fadeMilliseconds: UInt32 = 1000

    /// `chiclets` runs from 0 to 16 in quarters.
    func show(displayID: CGDirectDisplayID, image: Image = .brightness, chiclets: Double) {
        let quarters = UInt32((chiclets * 4).rounded())
        if !helperMissing, let helper = helper() {
            // The HUD fills filled/total of its 16 chiclets, so 64 quarters show fine steps.
            helper.showImage(
                image.rawValue, onDisplayID: displayID, priority: Self.priority,
                msecUntilFade: Self.fadeMilliseconds, filledChiclets: quarters, totalChiclets: 64, locked: false)
        } else {
            panel.show(displayID: displayID, image: image, quarters: quarters)
        }
    }

    private func helper() -> OSDUIHelper? {
        if connection == nil {
            let connection = NSXPCConnection(machServiceName: "com.apple.OSDUIHelper")
            connection.remoteObjectInterface = NSXPCInterface(with: OSDUIHelper.self)
            connection.invalidationHandler = { [weak self] in
                DispatchQueue.main.async { self?.connection = nil }
            }
            connection.resume()
            self.connection = connection
        }
        return connection?.remoteObjectProxyWithErrorHandler { [weak self] error in
            log.error("OSDUIHelper: \(error.localizedDescription, privacy: .public)")
            // Invalid means the service does not exist; interruptions just relaunch it.
            guard (error as NSError).code == NSXPCConnectionInvalid else { return }
            DispatchQueue.main.async { self?.helperMissing = true }
        } as? OSDUIHelper
    }
}

/// A look-alike of the classic HUD: a symbol over 16 chiclets near the bottom of the display.
@MainActor
private final class HUDPanel {
    private let window: NSPanel
    private let bar = ChicletBar(frame: NSRect(x: 20, y: 20, width: 160, height: 8))
    private let symbol = NSImageView(frame: NSRect(x: 40, y: 52, width: 120, height: 120))
    private var hide: DispatchWorkItem?

    init() {
        let size = NSSize(width: 200, height: 200)
        window = NSPanel(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        window.appearance = NSAppearance(named: .vibrantDark)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 18
        background.layer?.masksToBounds = true

        symbol.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 108, weight: .light)
        symbol.contentTintColor = NSColor.white.withAlphaComponent(0.7)

        background.addSubview(symbol)
        background.addSubview(bar)
        window.contentView = background
    }

    func show(displayID: CGDirectDisplayID, image: HUD.Image, quarters: UInt32) {
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
        }
        guard let frame = screen?.frame else { return }
        symbol.image = NSImage(systemSymbolName: image.symbol, accessibilityDescription: nil)
        bar.quarters = quarters
        window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2, y: frame.minY + 140))
        window.alphaValue = 1
        window.orderFrontRegardless()

        hide?.cancel()
        let hide = DispatchWorkItem { [window] in
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.3
                window.animator().alphaValue = 0
            }
        }
        self.hide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: hide)
    }
}

private final class ChicletBar: NSView {
    var quarters: UInt32 = 0 {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let gap: CGFloat = 1
        let width = (bounds.width - gap * 15) / 16
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()
        NSColor.white.withAlphaComponent(0.8).setFill()
        for index in 0..<16 {
            let fill = min(max(CGFloat(quarters) / 4 - CGFloat(index), 0), 1)
            if fill == 0 { break }
            NSRect(x: CGFloat(index) * (width + gap), y: 0, width: width * fill, height: bounds.height).fill()
        }
    }
}
