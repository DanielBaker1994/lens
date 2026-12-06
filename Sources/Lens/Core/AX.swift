import AppKit
import ApplicationServices

/// Thin Accessibility helpers. Every call is bounded by a 0.5 s messaging timeout so a hung app can't freeze Lens.
enum AX {
    static func copy(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success else { return nil }
        return v
    }

    /// The attribute as text: strings, attributed strings, URLs and numbers.
    static func string(_ el: AXUIElement, _ attr: String) -> String? {
        guard let v = copy(el, attr) else { return nil }
        if let s = v as? String { return s }
        if let a = v as? NSAttributedString { return a.string }
        if let u = v as? URL { return u.absoluteString }
        return nil
    }

    static func element(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
        guard let v = copy(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static func elements(_ el: AXUIElement, _ attr: String) -> [AXUIElement] {
        guard let v = copy(el, attr) as? [AnyObject] else { return [] }
        return v.compactMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
    }

    static func role(_ el: AXUIElement) -> String? { string(el, kAXRoleAttribute) }

    static func pid(_ el: AXUIElement) -> pid_t {
        var p: pid_t = 0
        AXUIElementGetPid(el, &p)
        return p
    }

    static func isSettable(_ el: AXUIElement, _ attr: String) -> Bool {
        var s: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(el, attr as CFString, &s) == .success && s.boolValue
    }

    static func app(_ pid: pid_t) -> AXUIElement {
        let el = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(el, 0.5)
        return el
    }

    /// Chrome/Electron build their web accessibility tree only when asked. Returns how it was asked:
    /// "manual" (AXManualAccessibility: Electron), "enhanced" (AXEnhancedUserInterface: Chrome, already on),
    /// "enhanced-new" (just switched on: the tree is still being built), or "none".
    static func enableWeb(_ app: AXUIElement, bundleID: String) -> String {
        if AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success {
            return "manual"
        }
        let browsers = ["com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser", "org.chromium.Chromium", "com.vivaldi"]
        guard browsers.contains(where: { bundleID.hasPrefix($0) }) else { return "none" }
        if (copy(app, "AXEnhancedUserInterface") as? Bool) == true { return "enhanced" }
        // Chrome may report an error yet still switch it on: trust a read-back, not the return code
        _ = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        return (copy(app, "AXEnhancedUserInterface") as? Bool) == true ? "enhanced-new" : "none"
    }

    /// Selected text in web content (Chrome/Safari): AXSelectedTextMarkerRange → AXStringForTextMarkerRange.
    /// nil = the element has no marker API; "" = it does, and nothing is selected.
    static func webSelection(_ el: AXUIElement) -> String? {
        guard let range = copy(el, "AXSelectedTextMarkerRange") else { return nil }
        var v: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(el, "AXStringForTextMarkerRange" as CFString, range, &v) == .success else {
            return ""
        }
        if let s = v as? String { return s }
        if let a = v as? NSAttributedString { return a.string }
        return ""
    }

    /// Position + size (top-left origin of the primary display), nil when the element has none.
    static func frame(_ el: AXUIElement) -> CGRect? {
        guard let p = copy(el, kAXPositionAttribute), let s = copy(el, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var pt = CGPoint.zero, sz = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &pt)
        AXValueGetValue(s as! AXValue, .cgSize, &sz)
        return sz.width > 0 && sz.height > 0 ? CGRect(origin: pt, size: sz) : nil
    }

    static let editableRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField"]
}
