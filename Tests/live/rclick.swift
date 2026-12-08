// rclick X Y: a real right click (move, down, 60 ms, up) at screen point X,Y (opens context menus)
import CoreGraphics
import Foundation
let a = CommandLine.arguments, p = CGPoint(x: Double(a[1])!, y: Double(a[2])!)
let src = CGEventSource(stateID: .hidSystemState)
CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .right)?.post(tap: .cghidEventTap)
usleep(80000)
for (t, d) in [(CGEventType.rightMouseDown, 60000 as UInt32), (.rightMouseUp, 0)] {
    let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .right)!
    e.setIntegerValueField(.mouseEventClickState, value: 1)
    e.post(tap: .cghidEventTap)
    usleep(d)
}
