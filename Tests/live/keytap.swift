// keytap CODE [cmd|ctrl|hyper]: posts one key press (36 Enter, 53 Esc, 125 Down, 49 Space) to the frontmost app
import CoreGraphics
import Foundation
let a = CommandLine.arguments
let code = CGKeyCode(Int(a[1])!)
let src = CGEventSource(stateID: .hidSystemState)
var f: CGEventFlags = []
if a.count > 2 { f = a[2] == "hyper" ? [.maskCommand, .maskControl, .maskAlternate, .maskShift] : a[2] == "ctrl" ? .maskControl : .maskCommand }
for down in [true, false] {
    let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
    e.flags = f
    e.post(tap: .cghidEventTap)
}
usleep(30000)   // exiting at once drops the events before macOS delivers them
