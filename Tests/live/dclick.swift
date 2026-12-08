// dclick X Y: a real double click at screen point X,Y (click count 1, then 2)
import CoreGraphics
import Foundation
let a = CommandLine.arguments, p = CGPoint(x: Double(a[1])!, y: Double(a[2])!)
let src = CGEventSource(stateID: .hidSystemState)
CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
usleep(80000)
for n in [1, 2] {
    for (t, d) in [(CGEventType.leftMouseDown, 40000 as UInt32), (.leftMouseUp, 60000)] {
        let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!
        e.setIntegerValueField(.mouseEventClickState, value: Int64(n))
        e.post(tap: .cghidEventTap)
        usleep(d)
    }
}
