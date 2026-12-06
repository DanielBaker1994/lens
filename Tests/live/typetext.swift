// typetext "text": types text into the frontmost app (\n = Return)
import CoreGraphics
import Foundation
let src = CGEventSource(stateID: .hidSystemState)
for ch in CommandLine.arguments[1] {
    if ch == "\n" {
        for down in [true, false] { CGEvent(keyboardEventSource: src, virtualKey: 36, keyDown: down)!.post(tap: .cghidEventTap) }
    } else {
        var u = Array(String(ch).utf16)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)!
            e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u)
            e.post(tap: .cghidEventTap)
        }
    }
    usleep(12000)
}
