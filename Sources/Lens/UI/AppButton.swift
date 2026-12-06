import AppKit
import ApplicationServices
import LensCore

/// A small Lens button in the corner of Outlook, Webex, Ghostty, Finder (and Chrome on Outlook Web): click = the popup.
/// × hides it until you leave that app and come back. Usage: `button.onClick = { toggle() }; button.start()`
@MainActor
final class AppButton {
    var onClick: (() -> Void)?
    var isSuppressed: () -> Bool = { false }
    /// apps the button can appear in: menu title + bundle id (Chrome only on Outlook Web)
    static let apps: [(name: String, id: String)] = [("Outlook", "com.microsoft.Outlook"), ("Outlook Web (Chrome)", "com.google.Chrome"),
                                                    ("Webex", "Cisco-Systems.Spark"), ("Ghostty", "com.mitchellh.ghostty"), ("Finder", "com.apple.finder")]
    static func isOn(_ id: String) -> Bool { UserDefaults.standard.object(forKey: "button." + id) as? Bool ?? true }
    static func set(_ id: String, _ on: Bool) { UserDefaults.standard.set(on, forKey: "button." + id) }

    private let panel = ButtonPanel()
    private var timer: Timer?
    private var dismissedPID: pid_t?
    private var webEnabled: pid_t?
    private var onOutlookWeb = false

    func start() {
        panel.onClick = { [weak self] in self?.onClick?() }
        panel.onDismiss = { [weak self] in
            self?.dismissedPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            self?.panel.orderOut(nil)
            Log.info("button", "dismissed until you come back to the app")
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    }

    private func tick() {
        guard AXIsProcessTrusted(), !isSuppressed(), let front = NSWorkspace.shared.frontmostApplication,
              let id = front.bundleIdentifier else { return panel.orderOut(nil) }
        if dismissedPID != nil && dismissedPID != front.processIdentifier { dismissedPID = nil }   // left the app: back next time
        guard Self.apps.contains(where: { $0.id == id }), Self.isOn(id), dismissedPID == nil else { return panel.orderOut(nil) }
        let app = AX.app(front.processIdentifier)
        guard let win = AX.element(app, kAXFocusedWindowAttribute), let frame = Self.frame(of: win), frame.width > 300 else { return panel.orderOut(nil) }
        if id == "com.google.Chrome" {   // Chrome: only on Outlook Web
            if webEnabled != front.processIdentifier { _ = AX.enableWeb(app, bundleID: id); webEnabled = front.processIdentifier }
            let url = AX.element(app, kAXFocusedUIElementAttribute).flatMap { ContextCapture.webURL(from: $0) }
                ?? ContextCapture.findWebArea(in: win).flatMap { AX.string($0, "AXURL") } ?? ""
            if !url.isEmpty { onOutlookWeb = url.range(of: DefaultActions.outlookWebURLPattern, options: .regularExpression) != nil }
            guard onOutlookWeb else { return panel.orderOut(nil) }   // an unreadable URL keeps the last answer (no flicker)
        }
        // bottom-right corner of the window, in Cocoa coordinates (AX is top-left of the primary display)
        let h = NSScreen.screens.first?.frame.height ?? 0
        panel.setFrameOrigin(NSPoint(x: frame.maxX - ButtonPanel.size.width - 22, y: h - frame.maxY + 22))
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private static func frame(of el: AXUIElement) -> CGRect? {
        guard let p = AX.copy(el, kAXPositionAttribute), let s = AX.copy(el, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt)
        AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return CGRect(origin: pt, size: sz)
    }
}

/// The floating round button with a small × on its corner; never takes focus from the app under it.
final class ButtonPanel: NSPanel {
    static let size = NSSize(width: 40, height: 40)
    var onClick: (() -> Void)?
    var onDismiss: (() -> Void)?

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let main = FirstClickButton(frame: NSRect(x: 4, y: 0, width: 34, height: 34))
        main.bezelStyle = .circular
        main.isBordered = false
        main.wantsLayer = true
        main.layer?.cornerRadius = 17
        main.layer?.backgroundColor = NSColor(calibratedRed: 0.07, green: 0.25, blue: 0.88, alpha: 0.92).cgColor
        main.image = NSImage(systemSymbolName: "sparkle.magnifyingglass", accessibilityDescription: "Lens")?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .semibold))
        main.contentTintColor = .white
        main.toolTip = "Lens (or hyper+space)"
        main.target = self
        main.action = #selector(clicked)
        let close = FirstClickButton(frame: NSRect(x: 26, y: 26, width: 14, height: 14))
        close.bezelStyle = .circular
        close.isBordered = false
        close.wantsLayer = true
        close.layer?.cornerRadius = 7
        close.layer?.backgroundColor = NSColor(white: 0.15, alpha: 0.9).cgColor
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Hide until next time")?
            .withSymbolConfiguration(.init(pointSize: 7, weight: .bold))
        close.contentTintColor = .white
        close.toolTip = "Hide until you come back to this app"
        close.target = self
        close.action = #selector(dismissed)
        let v = NSView(frame: NSRect(origin: .zero, size: Self.size))
        v.addSubview(main)
        v.addSubview(close)
        contentView = v
    }

    override var canBecomeKey: Bool { false }
    @objc private func clicked() { Log.info("button", "clicked"); onClick?() }
    @objc private func dismissed() { onDismiss?() }
}

/// Takes the first click even though Lens isn't the active app (otherwise macOS spends it on focusing the panel).
final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
