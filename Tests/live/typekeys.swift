// typekeys "text": types ASCII text with real US-layout key codes (+ Shift), like a keyboard; \n = Return.
// More reliable than typetext's Unicode-string events, which macOS sometimes drops. Usage: typekeys 'pdf !review'
import CoreGraphics
import Foundation
let plain: [Character: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14,
    "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27,
    "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41,
    "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, " ": 49, "`": 50, "\n": 36,
]
let shifted: [Character: Character] = [
    "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0", "_": "-", "+": "=",
    "{": "[", "}": "]", "|": "\\", ":": ";", "\"": "'", "<": ",", ">": ".", "?": "/", "~": "`",
]
let src = CGEventSource(stateID: .privateState)   // its own modifier state: a Shift never sticks to later keys
for ch in CommandLine.arguments[1] {
    var key = Character(ch.lowercased())
    var shift = ch.isUppercase
    if let base = shifted[ch] { key = base; shift = true }
    guard let code = plain[key] else { continue }
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
        e.flags = shift ? .maskShift : []
        e.post(tap: .cghidEventTap)
    }
    usleep(20000)
}
usleep(30000)
