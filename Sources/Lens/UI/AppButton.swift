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

    private let panel = BadgePanel()
    private var timer: Timer?
    private var dismissedPID: pid_t?
    private var webEnabled: pid_t?
    private var onOutlookWeb = false

    func start() {
        panel.onClick = { [weak self] in Log.info("button", "clicked"); self?.onClick?() }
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
        // left edge, a little above the middle; half tucked outside the window when the screen has room (Cocoa coords)
        let f = GrammarBadge.cocoa(frame)
        let screen = NSScreen.screens.first { $0.frame.intersects(f) }?.visibleFrame ?? f
        let x = f.minX - 20 >= screen.minX ? f.minX - 20 : f.minX + 4
        panel.showLens(at: NSPoint(x: x, y: f.maxY - f.height * 0.42 - 20))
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
