import Foundation

/// The pure rules of the inline Rename (⌘R on Recent Files / Recent Screenshots): which part of the name is pre-selected and
/// what ⏎ accepts. The palette shows the error under the box and stays in rename mode, so the typed text is never lost.
public enum RecentRename {
    /// The UTF-16 range to select when the box opens: everything before the last `.ext` (a leading dot is part of the stem:
    /// `.zshrc` selects all; `a.tar.gz` selects `a.tar`), so typing replaces the name and keeps `.png`.
    public static func stemRange(_ name: String) -> NSRange {
        let ns = name as NSString
        let dot = ns.range(of: ".", options: .backwards)
        if dot.location == NSNotFound || dot.location == 0 || dot.location == ns.length - 1 {
            return NSRange(location: 0, length: ns.length)
        }
        return NSRange(location: 0, length: dot.location)
    }

    public enum Check: Equatable, Sendable {
        case unchanged
        case ok(String)
        case invalid(String)
    }

    /// `exists(name)`: is there already a file of that name next to the old one (the same name in other letters is the file itself).
    public static func validate(typed: String, old: String, exists: (String) -> Bool) -> Check {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .invalid("Type a name") }
        if name.contains("/") { return .invalid("A name can't contain “/”") }
        if name == old { return .unchanged }
        if name.lowercased() != old.lowercased(), exists(name) { return .invalid("“\(name)” already exists") }
        return .ok(name)
    }
}
