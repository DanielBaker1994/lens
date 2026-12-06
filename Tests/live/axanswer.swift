// axanswer: fill the first text field of a dialog shown by a process named NAME and press its BUTTON (Accessibility
// only, no Apple Events). Usage: axanswer Lens|PID "secret" OK   → exit 0 when answered, 1 when no such dialog.
import AppKit
import ApplicationServices
let a = CommandLine.arguments
guard a.count >= 4 else { print("usage: axanswer NAME TEXT BUTTON"); exit(2) }
func attr(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
func kids(_ e: AXUIElement) -> [AXUIElement] { (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
func all(_ e: AXUIElement, _ d: Int = 0) -> [AXUIElement] { d > 6 ? [] : [e] + kids(e).flatMap { all($0, d + 1) } }
let pids: [pid_t] = Int32(a[1]).map { [$0] } ?? NSWorkspace.shared.runningApplications
    .filter { $0.localizedName == a[1] || $0.executableURL?.lastPathComponent == a[1] }.map(\.processIdentifier)
for pid in pids {
    let ax = AXUIElementCreateApplication(pid)
    for w in (attr(ax, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
        let els = all(w)
        guard let field = els.first(where: { ["AXTextField", "AXSecureTextField"].contains(attr($0, kAXRoleAttribute) as? String ?? "") || (attr($0, kAXSubroleAttribute) as? String) == "AXSecureTextField" }),
              let button = els.first(where: { (attr($0, kAXRoleAttribute) as? String) == "AXButton" && (attr($0, kAXTitleAttribute) as? String) == a[3] }) else { continue }
        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, a[2] as CFString)
        AXUIElementPerformAction(button, kAXPressAction as CFString)
        print("answered pid \(pid)"); exit(0)
    }
}
exit(1)
