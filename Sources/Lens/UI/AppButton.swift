import AppKit
import ApplicationServices
import LensCore

/// A high-contrast Liquid Glass Lens button on the right edge of Outlook, Outlook Web / Gmail (Chrome), Webex, Ghostty, and Finder.
/// Placed on the right edge so it never covers Ghostty's left-side `herdr` agents tab or Outlook's left folder rail.
/// Click = open popup; hover × = hide until you leave that app and come back.
@MainActor
final class AppButton {
    var onClick: (() -> Void)?
    var isSuppressed: () -> Bool = { false }
    var hotkeySpec: () -> String = { "hyper+space" }

    /// Apps the button can appear in: menu title + bundle id (Chrome only on Outlook Web / Gmail).
    static let apps: [(name: String, id: String)] = [
        ("Outlook", "com.microsoft.Outlook"),
        ("Outlook Web / Gmail (Chrome)", "com.google.Chrome"),
        ("Webex", "Cisco-Systems.Spark"),
        ("Ghostty", "com.mitchellh.ghostty"),
        ("Finder", "com.apple.finder"),
    ]
    static func isOn(_ id: String) -> Bool { UserDefaults.standard.object(forKey: "button." + id) as? Bool ?? true }
    static func set(_ id: String, _ on: Bool) { UserDefaults.standard.set(on, forKey: "button." + id) }

    private let panel = BadgePanel()
    private var timer: Timer?
    private var dismissedPID: pid_t?
    private var webEnabled: pid_t?
    private var onWebmail = false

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
        if id == "com.google.Chrome" {
            // Only enable Chrome's AXEnhancedUserInterface when the window title already looks like Outlook Web or Gmail
            // (avoids slowing down normal browsing across every Chrome tab).
            let title = (AX.string(win, kAXTitleAttribute) ?? "").lowercased()
            let looksLikeMail = title.contains("outlook") || title.contains("gmail") || title.contains("mail -")
            guard looksLikeMail else {
                onWebmail = false
                return panel.orderOut(nil)
            }
            if webEnabled != front.processIdentifier { _ = AX.enableWeb(app, bundleID: id); webEnabled = front.processIdentifier }
            let url = AX.element(app, kAXFocusedUIElementAttribute).flatMap { ContextCapture.webURL(from: $0) }
                ?? ContextCapture.findWebArea(in: win).flatMap { AX.string($0, "AXURL") } ?? ""
            if !url.isEmpty { onWebmail = url.range(of: DefaultActions.webmailURLPattern, options: .regularExpression) != nil }
            guard onWebmail else { return panel.orderOut(nil) }   // an unreadable URL keeps the last answer (no flicker)
        }
        // Right edge, ~38% down from top (Cocoa coords): half tucked outside the right edge when screen has room,
        // else docked cleanly inside the right edge (never covers Ghostty's left-side herdr agents tab or Outlook's folder rail).
        let f = GrammarBadge.cocoa(frame)
        let screen = NSScreen.screens.first { $0.frame.intersects(f) }?.visibleFrame ?? f
        let x = f.maxX + 20 <= screen.maxX ? f.maxX - 20 : f.maxX - 42
        let y = max(screen.minY + 8, min(f.maxY - f.height * 0.38 - 20, screen.maxY - 48))
        panel.showLens(at: NSPoint(x: x, y: y), hotkey: HotkeyFormat.display(hotkeySpec()))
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
