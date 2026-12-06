// axcount PID ROLE: how many elements with ROLE (e.g. AXTextField) the app's windows hold. Usage: axcount 123 AXTextField
import ApplicationServices
let a = CommandLine.arguments
func kids(_ e: AXUIElement, _ attr: String) -> [AXUIElement] {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? (v as? [AXUIElement] ?? []) : []
}
func count(_ e: AXUIElement, depth: Int = 0) -> Int {
    var r: CFTypeRef?
    AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &r)
    let me = (r as? String) == a[2] ? 1 : 0
    return depth > 30 ? me : me + kids(e, kAXChildrenAttribute).reduce(0) { $0 + count($1, depth: depth + 1) }
}
print(kids(AXUIElementCreateApplication(pid_t(a[1])!), kAXWindowsAttribute).reduce(0) { $0 + count($1) })
