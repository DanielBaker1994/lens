// axfocus PID LABEL: focus the first visible text area whose description is LABEL in the app's front window
import ApplicationServices
import Foundation
let a = CommandLine.arguments
let app = AXUIElementCreateApplication(pid_t(a[1])!)
func v(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var r: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &r) == .success ? r : nil }
var found: AXUIElement?
func walk(_ e: AXUIElement, _ d: Int) {
    if found != nil || d > 40 { return }
    if (v(e, kAXRoleAttribute) as? String) == "AXTextArea", (v(e, kAXDescriptionAttribute) as? String) == a[2] {
        var sz = CGSize.zero
        if let s = v(e, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() { AXValueGetValue(s as! AXValue, .cgSize, &sz) }
        if sz.height > 20 { found = e; return }
    }
    for c in (v(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(c, d + 1) }
}
guard let w = v(app, kAXFocusedWindowAttribute) else { print("no window"); exit(1) }
walk(w as! AXUIElement, 0)
guard let f = found else { print("not found"); exit(1) }
print("focus →", AXUIElementSetAttributeValue(f, kAXFocusedAttribute as CFString, kCFBooleanTrue).rawValue)
