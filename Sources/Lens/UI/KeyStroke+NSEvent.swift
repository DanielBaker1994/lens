import AppKit
import LensCore

extension KeyStroke {
    /// The pure key press a panel's key monitor hands to `NavigationKey.classify`.
    /// Usage: `NavigationKey.classify(KeyStroke(event), allowBareVimKeys: true)`
    init(_ e: NSEvent) {
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        self.init(keyCode: e.keyCode, characters: e.charactersIgnoringModifiers ?? "",
                  cmd: f.contains(.command), ctrl: f.contains(.control), opt: f.contains(.option), shift: f.contains(.shift))
    }
}
