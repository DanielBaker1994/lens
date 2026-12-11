// keytap CODE [cmd|ctrl|shift|hyper, joined with +: cmd+shift]: posts one key press (36 Enter, 53 Esc, 125 Down, 49 Space) to the frontmost app
import CoreGraphics
import Foundation
let a = CommandLine.arguments
let code = CGKeyCode(Int(a[1])!)
let src = CGEventSource(stateID: .hidSystemState)
var f: CGEventFlags = []
if a.count > 2 {
    for m in a[2].split(separator: "+") {
        switch m {
        case "hyper": f.formUnion([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        case "ctrl": f.insert(.maskControl)
        case "shift": f.insert(.maskShift)
        default: f.insert(.maskCommand)
        }
    }
}
for down in [true, false] {
    let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
    e.flags = f
    e.post(tap: .cghidEventTap)
}
usleep(30000)   // exiting at once drops the events before macOS delivers them
