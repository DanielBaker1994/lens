// axfocus2 PID LABEL: focus the first element of ANY text role (text field, search field, combo box, text area) whose description,
// title or placeholder is LABEL in the app's front window (To, Cc, Add a subject, Search …)
import ApplicationServices
import Foundation
let a = CommandLine.arguments
let app = AXUIElementCreateApplication(pid_t(a[1])!)
func v(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var r: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &r) == .success ? r : nil }
let roles: Set<String> = ["AXTextField", "AXSearchField", "AXComboBox", "AXTextArea"]
var found: AXUIElement?
func walk(_ e: AXUIElement, _ d: Int) {
    if found != nil || d > 40 { return }
    if let r = v(e, kAXRoleAttribute) as? String, roles.contains(r),
       [kAXDescriptionAttribute, kAXTitleAttribute, kAXPlaceholderValueAttribute].contains(where: { (v(e, $0) as? String) == a[2] }) { found = e; return }
    for c in (v(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(c, d + 1) }
}
guard let w = v(app, kAXFocusedWindowAttribute) else { print("no window"); exit(1) }
walk(w as! AXUIElement, 0)
guard let f = found else { print("not found"); exit(1) }
print("focus →", AXUIElementSetAttributeValue(f, kAXFocusedAttribute as CFString, kCFBooleanTrue).rawValue, v(f, kAXRoleAttribute) as? String ?? "")
