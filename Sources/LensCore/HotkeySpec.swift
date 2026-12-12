import Foundation

/// `hyper+space`, `cmd+shift+l` → (virtual key code, Carbon modifier bits). Same spec syntax as bansho.
/// Usage: `let (code, mods) = try HotkeySpec.parse("hyper+space")`
public enum HotkeySpec {
    public static let cmd: UInt32 = 0x0100, shift: UInt32 = 0x0200, opt: UInt32 = 0x0800, ctrl: UInt32 = 0x1000

    public struct ParseError: Error, CustomStringConvertible, Sendable {
        public let description: String
    }

    public static func parse(_ raw: String) throws -> (code: UInt32, mods: UInt32) {
        let spec = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !spec.isEmpty else { throw ParseError(description: "empty hotkey") }
        let modsPart: String, key: String
        if spec.hasSuffix("++") {
            modsPart = String(spec.dropLast(2)); key = "="
        } else if let plus = spec.lastIndex(of: "+") {
            modsPart = String(spec[..<plus]); key = String(spec[spec.index(after: plus)...])
        } else {
            modsPart = ""; key = spec
        }
        var mods: UInt32 = 0
        for m in modsPart.split(separator: "+") {
            switch m {
            case "hyper": mods |= cmd | ctrl | opt | shift
            case "cmd", "command": mods |= cmd
            case "ctrl", "control": mods |= ctrl
            case "opt", "option", "alt": mods |= opt
            case "shift": mods |= shift
            default: throw ParseError(description: "unknown modifier '\(m)' in '\(spec)'")
            }
        }
        guard let code = keyCodes[key] else { throw ParseError(description: "unknown key '\(key)' in '\(spec)'") }
        guard mods != 0 else { throw ParseError(description: "'\(spec)' has no modifier") }
        return (code, mods)
    }

    static let keyCodes: [String: UInt32] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
        "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
        "p": 35, "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44,
        "slash": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50, "delete": 51, "esc": 53,
        "escape": 53, "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "up": 126, "down": 125, "left": 123, "right": 124, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]
}
