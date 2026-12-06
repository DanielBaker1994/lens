// keytap CODE [cmd|hyper]: posts one key press (36 Enter, 53 Esc, 125 Down, 49 Space) to the frontmost app
import CoreGraphics
let a = CommandLine.arguments
let code = CGKeyCode(Int(a[1])!)
let src = CGEventSource(stateID: .hidSystemState)
let d = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true)!
let u = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)!
var f: CGEventFlags = []
if a.count > 2 { f = a[2] == "hyper" ? [.maskCommand, .maskControl, .maskAlternate, .maskShift] : .maskCommand }
d.flags = f; u.flags = f
d.post(tap: .cghidEventTap); u.post(tap: .cghidEventTap)
