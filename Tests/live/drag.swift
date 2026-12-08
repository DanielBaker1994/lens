// drag X1 Y1 X2 Y2 [MODS]: press at X1,Y1, move in small steps (so AppKit starts a drag session), release at X2,Y2.
// MODS "cmd" holds ⌘ on the press (⌘-click adds a row to the selection without dragging when X1,Y1 = X2,Y2).
import CoreGraphics
import Foundation
let a = CommandLine.arguments
let p1 = CGPoint(x: Double(a[1])!, y: Double(a[2])!), p2 = CGPoint(x: Double(a[3])!, y: Double(a[4])!)
let src = CGEventSource(stateID: .hidSystemState)
let flags: CGEventFlags = a.count > 5 && a[5] == "cmd" ? .maskCommand : []
func post(_ t: CGEventType, _ p: CGPoint) {
    let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!
    e.flags = flags
    e.setIntegerValueField(.mouseEventClickState, value: 1)
    e.post(tap: .cghidEventTap)
}
post(.mouseMoved, p1); usleep(150000)
post(.leftMouseDown, p1); usleep(250000)
if p1 != p2 {
    for i in 1...40 {
        let t = Double(i) / 40
        post(.leftMouseDragged, CGPoint(x: p1.x + (p2.x - p1.x) * t, y: p1.y + (p2.y - p1.y) * t))
        usleep(25000)
    }
    usleep(400000)
}
post(.leftMouseUp, p2); usleep(100000)
